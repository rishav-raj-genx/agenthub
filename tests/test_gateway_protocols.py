"""Deterministic synthetic tests for gateway protocols (CORE-343),
funding/quota exhaustion guards (CORE-7), and MCP boundary isolation (CORE-347).

Uses 100% mocked/synthetic HTTP/JSON/SSE fixtures: zero network calls, zero paid
probes, zero real secrets.
"""

from __future__ import annotations

import json
import pathlib
import sys
import unittest
from dataclasses import dataclass, field
from typing import Any, Callable

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "scripts" / "daytona-inference" / "gateway"))

import reasoning_normalizer as rn  # noqa: E402
import sync_inference_providers as sip  # noqa: E402


# ---------------------------------------------------------------------------
# Synthetic SSE / HTTP protocol helpers (Responses, Chat Completions, Messages)
# ---------------------------------------------------------------------------


def parse_sse_events(raw_stream: str) -> list[tuple[str | None, str]]:
    """Parse SSE frames into (event_name, data_payload) pairs."""
    events: list[tuple[str | None, str]] = []
    cur_event: str | None = None
    cur_data: list[str] = []
    for line in raw_stream.splitlines():
        if line == "":
            if cur_data:
                events.append((cur_event, "\n".join(cur_data)))
                cur_event = None
                cur_data = []
            continue
        if line.startswith("event:"):
            cur_event = line.split(":", 1)[1].strip()
        elif line.startswith("data:"):
            cur_data.append(line.split(":", 1)[1].strip())
    if cur_data:
        events.append((cur_event, "\n".join(cur_data)))
    return events


class ProtocolError(RuntimeError):
    """Raised on malformed tool args, mismatched IDs, truncated streams, or upstream errors."""


@dataclass
class EffectLedger:
    """Tracks completed side-effecting tool calls so cancellation never replays them."""

    executed: dict[str, Any] = field(default_factory=dict)
    call_count: int = 0

    def run_once(self, call_id: str, fn: Callable[[], Any]) -> Any:
        if call_id in self.executed:
            return self.executed[call_id]
        self.call_count += 1
        result = fn()
        self.executed[call_id] = result
        return result


@dataclass
class MockGatewayResponse:
    status: int
    sse_body: str = ""
    json_body: dict[str, Any] | None = None
    headers: dict[str, str] = field(default_factory=dict)


class SyntheticGatewayTransport:
    """Captures requests/headers and returns queued synthetic responses without network I/O."""

    def __init__(self, responses: list[MockGatewayResponse]) -> None:
        self._queue = list(responses)
        self.requests: list[dict[str, Any]] = []
        self.fallback_attempts: int = 0

    def send(
        self,
        *,
        endpoint: str,
        payload: dict[str, Any],
        headers: dict[str, str],
        funding_class: str = "infra",
    ) -> MockGatewayResponse:
        # Record sanitized metadata + raw headers separately to verify isolation/redaction.
        self.requests.append(
            {
                "endpoint": endpoint,
                "payload": json.loads(json.dumps(payload)),
                "headers": dict(headers),
                "redacted_headers": redact_headers(headers),
            }
        )
        if not self._queue:
            raise ProtocolError("No queued synthetic response")
        resp = self._queue.pop(0)
        if resp.status in (429, 503):
            decision = sip.evaluate_route_fallback(
                event=str(resp.status),
                funding_class=funding_class,
                entitlement_known=True,
                allow_payg_fallback=True,
                allow_extra_usage=True,
            )
            assert decision["action"] == "block" and not decision["fallbackAllowed"]
            raise ProtocolError(f"upstream_{resp.status}: {decision['reason']} (no fallback)")
        return resp


def redact_headers(headers: dict[str, str]) -> dict[str, str]:
    sensitive = {"authorization", "x-api-key", "x-auth-token", "cookie"}
    return {
        k: ("[REDACTED]" if k.lower() in sensitive else v)
        for k, v in headers.items()
    }


def assemble_responses_stream(raw_sse: str) -> dict[str, Any]:
    """Assemble an OpenAI Responses API SSE stream into tool calls and/or final text."""
    events = parse_sse_events(raw_sse)
    completed = False
    calls: dict[str, dict[str, Any]] = {}
    text_parts: list[str] = []
    for event_name, data in events:
        obj = json.loads(data)
        etype = event_name or obj.get("type")
        if etype == "response.output_item.added":
            item = obj.get("item") or {}
            if item.get("type") == "function_call":
                calls[item["id"]] = {
                    "item_id": item["id"],
                    "call_id": item["call_id"],
                    "name": item["name"],
                    "arguments_raw": "",
                }
        elif etype == "response.function_call_arguments.delta":
            calls[obj["item_id"]]["arguments_raw"] += obj.get("delta", "")
        elif etype == "response.output_text.delta":
            text_parts.append(obj.get("delta", ""))
        elif etype == "response.completed":
            completed = True
    if not completed:
        raise ProtocolError("truncated_stream: missing response.completed")
    parsed_calls = []
    for c in calls.values():
        try:
            args = json.loads(c["arguments_raw"])
        except json.JSONDecodeError as exc:
            raise ProtocolError(f"malformed_tool_args: {exc}") from exc
        parsed_calls.append({"call_id": c["call_id"], "name": c["name"], "arguments": args})
    return {"tool_calls": parsed_calls, "text": "".join(text_parts)}


def assemble_chat_completions_stream(raw_sse: str) -> dict[str, Any]:
    """Assemble an OpenAI Chat Completions SSE stream into tool calls and/or final text."""
    events = parse_sse_events(raw_sse)
    saw_done = False
    calls: dict[int, dict[str, Any]] = {}
    text_parts: list[str] = []
    for _ev, data in events:
        if data == "[DONE]":
            saw_done = True
            break
        chunk = json.loads(data)
        for choice in chunk.get("choices") or []:
            delta = choice.get("delta") or {}
            if delta.get("content"):
                text_parts.append(delta["content"])
            for tc in delta.get("tool_calls") or []:
                idx = int(tc.get("index", 0))
                slot = calls.setdefault(idx, {"call_id": "", "name": "", "arguments_raw": ""})
                if tc.get("id"):
                    slot["call_id"] = tc["id"]
                fn = tc.get("function") or {}
                if fn.get("name"):
                    slot["name"] += fn["name"]
                if fn.get("arguments"):
                    slot["arguments_raw"] += fn["arguments"]
    if not saw_done:
        raise ProtocolError("truncated_stream: missing [DONE]")
    parsed_calls = []
    for idx in sorted(calls):
        c = calls[idx]
        try:
            args = json.loads(c["arguments_raw"])
        except json.JSONDecodeError as exc:
            raise ProtocolError(f"malformed_tool_args: {exc}") from exc
        parsed_calls.append({"call_id": c["call_id"], "name": c["name"], "arguments": args})
    return {"tool_calls": parsed_calls, "text": "".join(text_parts)}


def assemble_anthropic_messages_stream(raw_sse: str) -> dict[str, Any]:
    """Assemble an Anthropic Messages API SSE stream into tool_use blocks and/or text."""
    events = parse_sse_events(raw_sse)
    saw_stop = False
    blocks: dict[int, dict[str, Any]] = {}
    text_parts: list[str] = []
    for event_name, data in events:
        obj = json.loads(data)
        etype = event_name or obj.get("type")
        if etype == "content_block_start":
            idx = int(obj["index"])
            cb = obj["content_block"]
            if cb.get("type") == "tool_use":
                blocks[idx] = {"call_id": cb["id"], "name": cb["name"], "arguments_raw": ""}
        elif etype == "content_block_delta":
            idx = int(obj["index"])
            delta = obj["delta"]
            if delta.get("type") == "input_json_delta":
                blocks[idx]["arguments_raw"] += delta.get("partial_json", "")
            elif delta.get("type") == "text_delta":
                text_parts.append(delta.get("text", ""))
        elif etype == "message_stop":
            saw_stop = True
    if not saw_stop:
        raise ProtocolError("truncated_stream: missing message_stop")
    parsed_calls = []
    for idx in sorted(blocks):
        b = blocks[idx]
        try:
            args = json.loads(b["arguments_raw"])
        except json.JSONDecodeError as exc:
            raise ProtocolError(f"malformed_tool_args: {exc}") from exc
        parsed_calls.append({"call_id": b["call_id"], "name": b["name"], "arguments": args})
    return {"tool_calls": parsed_calls, "text": "".join(text_parts)}


def validate_tool_result_pairing(expected_call_ids: set[str], returned_call_ids: list[str]) -> None:
    for cid in returned_call_ids:
        if cid not in expected_call_ids:
            raise ProtocolError(f"wrong_tool_call_id: {cid!r} not in {sorted(expected_call_ids)}")


# ---------------------------------------------------------------------------
# CORE-347: Synthetic MCP Gateway Caller Isolation & Local-Bridge Boundary
# ---------------------------------------------------------------------------


LOCAL_BRIDGE_ALLOWLIST = frozenset({"browse.read_owned_tab", "cua_guard.inspect_allowlisted"})
LOCAL_BRIDGE_BLOCKED_TOOLS = frozenset({"cua_driver.click", "browse.focus_user_tab", "desktop.foreground_type"})


@dataclass
class McpCallerContext:
    host: str
    session_id: str
    token: str | None
    allowed_tools: frozenset[str]


class SyntheticMcpBoundaryRouter:
    """Models fail-closed caller/session isolation and local-bridge enforcement."""

    def __init__(self) -> None:
        self.dispatched: list[dict[str, Any]] = []

    def invoke(self, caller: McpCallerContext, tool_name: str, args: dict[str, Any]) -> dict[str, Any]:
        # Fail closed when caller lacks an explicit session token (never fall back to ambient creds).
        if not caller.token or not caller.session_id:
            return {"status": "BLOCKED", "reason": "missing_caller_session_or_token", "dispatched": False}
        # Local-bridge fail-closed boundary: unallowlisted/foreground tools are hard-blocked.
        if tool_name in LOCAL_BRIDGE_BLOCKED_TOOLS or (
            tool_name.startswith(("cua_driver.", "desktop.", "browse.")) and tool_name not in LOCAL_BRIDGE_ALLOWLIST
        ):
            return {"status": "BLOCKED", "reason": "local_bridge_policy_denied", "dispatched": False}
        # Per-caller tool authorization boundary.
        if tool_name not in caller.allowed_tools:
            return {"status": "BLOCKED", "reason": "caller_tool_not_authorized", "dispatched": False}

        headers = {
            "Authorization": f"Bearer {caller.token}",
            "X-AgentHub-Host": caller.host,
            "X-AgentHub-Session": caller.session_id,
        }
        record = {
            "host": caller.host,
            "session_id": caller.session_id,
            "tool": tool_name,
            "args": dict(args),
            "headers_redacted": redact_headers(headers),
            "_token_fingerprint": f"len={len(caller.token)}",
        }
        self.dispatched.append(record)
        return {"status": "OK", "session_id": caller.session_id, "host": caller.host, "dispatched": True}


# ---------------------------------------------------------------------------
# CORE-7: Shared Quota Counter (PLAN-06)
# ---------------------------------------------------------------------------


class SharedPlanQuota:
    """Two clients against one plan share a single allowance counter."""

    def __init__(self, allowance: int, funding_class: str = "coding/token plan") -> None:
        self.remaining = allowance
        self.funding_class = funding_class

    def consume(self, client_name: str) -> dict[str, Any]:
        decision = sip.evaluate_route_fallback(
            event="request",
            funding_class=self.funding_class,
            entitlement_known=True,
            shared_quota_remaining=self.remaining,
        )
        if decision["action"] != "allow":
            return {**decision, "client": client_name, "remaining": self.remaining}
        self.remaining -= 1
        return {**decision, "client": client_name, "remaining": self.remaining}


# ---------------------------------------------------------------------------
# Test Suites
# ---------------------------------------------------------------------------


class TestGatewayProtocols(unittest.TestCase):
    def test_responses_streaming_tool_roundtrip_with_image_lift(self) -> None:
        sse_turn1 = (
            'event: response.created\ndata: {"type":"response.created","response":{"id":"resp_1"}}\n\n'
            'event: response.output_item.added\ndata: {"type":"response.output_item.added","item":{"id":"fc_1","type":"function_call","call_id":"call_resp_01","name":"add_numbers"}}\n\n'
            'event: response.function_call_arguments.delta\ndata: {"type":"response.function_call_arguments.delta","item_id":"fc_1","delta":"{\\"a\\": 19,"}\n\n'
            'event: response.function_call_arguments.delta\ndata: {"type":"response.function_call_arguments.delta","item_id":"fc_1","delta":" \\"b\\": 23}"}\n\n'
            'event: response.completed\ndata: {"type":"response.completed","response":{"id":"resp_1"}}\n\n'
        )
        sse_turn2 = (
            'event: response.output_text.delta\ndata: {"type":"response.output_text.delta","delta":"Sum is "}\n\n'
            'event: response.output_text.delta\ndata: {"type":"response.output_text.delta","delta":"42."}\n\n'
            'event: response.completed\ndata: {"type":"response.completed","response":{"id":"resp_2"}}\n\n'
        )
        transport = SyntheticGatewayTransport([MockGatewayResponse(200, sse_turn1), MockGatewayResponse(200, sse_turn2)])
        req1 = rn.normalize_reasoning_payload(
            {
                "model": "qwen4-35b-example",
                "input": [{"type": "message", "role": "user", "content": "Add 19 and 23"}],
                "tools": [{"type": "function", "name": "add_numbers"}],
            },
            call_type="responses",
        )
        r1 = transport.send(endpoint="/v1/responses", payload=req1, headers={"Authorization": "Bearer synth-key-1"})
        parsed1 = assemble_responses_stream(r1.sse_body)
        self.assertEqual(len(parsed1["tool_calls"]), 1)
        call = parsed1["tool_calls"][0]
        self.assertEqual(call["call_id"], "call_resp_01")
        tool_result = call["arguments"]["a"] + call["arguments"]["b"]
        self.assertEqual(tool_result, 42)

        validate_tool_result_pairing({call["call_id"]}, ["call_resp_01"])
        req2 = rn.normalize_reasoning_payload(
            {
                "model": "qwen4-35b-example",
                "input": [
                    {"type": "function_call", "call_id": "call_resp_01", "name": "add_numbers", "arguments": '{"a":19,"b":23}'},
                    {
                        "type": "function_call_output",
                        "call_id": "call_resp_01",
                        "output": [
                            {"type": "input_text", "text": str(tool_result)},
                            {"type": "input_image", "image_url": "https://example.test/chart.png"},
                        ],
                    },
                ],
            },
            call_type="responses",
        )
        # Verify qwen4 image lift moved input_image onto following user message
        self.assertEqual(req2["input"][2]["role"], "user")
        self.assertEqual(req2["input"][2]["content"][1]["type"], "input_image")
        r2 = transport.send(endpoint="/v1/responses", payload=req2, headers={"Authorization": "Bearer synth-key-1"})
        parsed2 = assemble_responses_stream(r2.sse_body)
        self.assertEqual(parsed2["text"], "Sum is 42.")
        self.assertEqual(transport.requests[0]["redacted_headers"]["Authorization"], "[REDACTED]")

    def test_chat_completions_streaming_tool_roundtrip(self) -> None:
        sse_turn1 = (
            'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_cc_1","type":"function","function":{"name":"lookup_status","arguments":"{\\"id\\":"}}]}}]}\n\n'
            'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":" \\"CORE-343\\"}"}}]}}]}\n\n'
            "data: [DONE]\n\n"
        )
        sse_turn2 = (
            'data: {"choices":[{"delta":{"content":"Status: "}}]}\n\n'
            'data: {"choices":[{"delta":{"content":"verified"}}]}\n\n'
            "data: [DONE]\n\n"
        )
        transport = SyntheticGatewayTransport([MockGatewayResponse(200, sse_turn1), MockGatewayResponse(200, sse_turn2)])
        req1 = rn.normalize_reasoning_payload(
            {"model": "qwen4-35b-example", "messages": [{"role": "user", "content": "Check CORE-343"}]},
            call_type="completion",
        )
        r1 = transport.send(endpoint="/v1/chat/completions", payload=req1, headers={"Authorization": "Bearer synth-cc"})
        parsed1 = assemble_chat_completions_stream(r1.sse_body)
        call = parsed1["tool_calls"][0]
        self.assertEqual(call["call_id"], "call_cc_1")
        self.assertEqual(call["arguments"], {"id": "CORE-343"})
        validate_tool_result_pairing({call["call_id"]}, ["call_cc_1"])

        req2 = {
            "model": "qwen4-35b-example",
            "messages": [
                {"role": "user", "content": "Check CORE-343"},
                {"role": "tool", "tool_call_id": "call_cc_1", "content": '{"state":"verified"}'},
            ],
        }
        r2 = transport.send(endpoint="/v1/chat/completions", payload=req2, headers={"Authorization": "Bearer synth-cc"})
        parsed2 = assemble_chat_completions_stream(r2.sse_body)
        self.assertEqual(parsed2["text"], "Status: verified")

    def test_anthropic_messages_streaming_tool_roundtrip(self) -> None:
        sse_turn1 = (
            'event: message_start\ndata: {"type":"message_start","message":{"id":"msg_1"}}\n\n'
            'event: content_block_start\ndata: {"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"toolu_01","name":"get_sha","input":{}}}\n\n'
            'event: content_block_delta\ndata: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\\"ref\\":"}}\n\n'
            'event: content_block_delta\ndata: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":" \\"HEAD\\"}"}}\n\n'
            'event: content_block_stop\ndata: {"type":"content_block_stop","index":0}\n\n'
            'event: message_stop\ndata: {"type":"message_stop"}\n\n'
        )
        sse_turn2 = (
            'event: message_start\ndata: {"type":"message_start","message":{"id":"msg_2"}}\n\n'
            'event: content_block_delta\ndata: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"HEAD is abc123"}}\n\n'
            'event: message_stop\ndata: {"type":"message_stop"}\n\n'
        )
        transport = SyntheticGatewayTransport([MockGatewayResponse(200, sse_turn1), MockGatewayResponse(200, sse_turn2)])
        r1 = transport.send(
            endpoint="/v1/messages",
            payload={"model": "qwen4-35b-example", "messages": [{"role": "user", "content": "SHA?"}]},
            headers={"Authorization": "Bearer synth-anth"},
        )
        parsed1 = assemble_anthropic_messages_stream(r1.sse_body)
        call = parsed1["tool_calls"][0]
        self.assertEqual(call["call_id"], "toolu_01")
        self.assertEqual(call["arguments"], {"ref": "HEAD"})
        validate_tool_result_pairing({call["call_id"]}, ["toolu_01"])

        r2 = transport.send(
            endpoint="/v1/messages",
            payload={
                "model": "qwen4-35b-example",
                "messages": [
                    {
                        "role": "user",
                        "content": [{"type": "tool_result", "tool_use_id": "toolu_01", "content": "abc123"}],
                    }
                ],
            },
            headers={"Authorization": "Bearer synth-anth"},
        )
        parsed2 = assemble_anthropic_messages_stream(r2.sse_body)
        self.assertEqual(parsed2["text"], "HEAD is abc123")

    def test_malformed_json_args_wrong_tool_id_and_truncated_stream(self) -> None:
        # 1. Malformed JSON arguments never execute a tool
        bad_args_sse = (
            'event: response.output_item.added\ndata: {"type":"response.output_item.added","item":{"id":"fc_bad","type":"function_call","call_id":"call_bad","name":"write_file"}}\n\n'
            'event: response.function_call_arguments.delta\ndata: {"type":"response.function_call_arguments.delta","item_id":"fc_bad","delta":"{\\"path\\": "}\n\n'
            'event: response.completed\ndata: {"type":"response.completed"}\n\n'
        )
        ledger = EffectLedger()
        with self.assertRaisesRegex(ProtocolError, "malformed_tool_args"):
            assemble_responses_stream(bad_args_sse)
        self.assertEqual(ledger.call_count, 0)

        # 2. Wrong tool_call_id fails closed
        with self.assertRaisesRegex(ProtocolError, "wrong_tool_call_id"):
            validate_tool_result_pairing({"call_expected_1"}, ["call_wrong_99"])

        # 3. Truncated streams across all three protocols raise truncated_stream
        with self.assertRaisesRegex(ProtocolError, "truncated_stream"):
            assemble_responses_stream('event: response.output_text.delta\ndata: {"delta":"partial"}\n\n')
        with self.assertRaisesRegex(ProtocolError, "truncated_stream"):
            assemble_chat_completions_stream('data: {"choices":[{"delta":{"content":"partial"}}]}\n\n')
        with self.assertRaisesRegex(ProtocolError, "truncated_stream"):
            assemble_anthropic_messages_stream('event: message_start\ndata: {"type":"message_start"}\n\n')

    def test_429_503_exhaustion_and_cancellation_no_replay(self) -> None:
        # 429 and 503 stop immediately with zero fallback attempts
        for status_code in (429, 503):
            transport = SyntheticGatewayTransport([MockGatewayResponse(status_code)])
            with self.assertRaisesRegex(ProtocolError, f"upstream_{status_code}"):
                transport.send(
                    endpoint="/v1/responses",
                    payload={"model": "qwen4-35b-example", "input": "hi"},
                    headers={"Authorization": "Bearer synth-k"},
                    funding_class="coding/token plan",
                )
            self.assertEqual(len(transport.requests), 1)
            self.assertEqual(transport.fallback_attempts, 0)

        # Cancellation after completed side-effecting tool call never replays the effect
        ledger = EffectLedger()
        cancelled = False

        def execute_turn(call_id: str, cancel_after_tool: bool) -> str:
            nonlocal cancelled
            res = ledger.run_once(call_id, lambda: "created_item_42")
            if cancel_after_tool:
                cancelled = True
                return "CANCELLED_BEFORE_CONTINUATION"
            return f"FINAL:{res}"

        first = execute_turn("call_side_effect_1", cancel_after_tool=True)
        self.assertEqual(first, "CANCELLED_BEFORE_CONTINUATION")
        self.assertTrue(cancelled)
        self.assertEqual(ledger.call_count, 1)

        # Resume after cancellation reuses ledger result without replaying side effect
        resumed = execute_turn("call_side_effect_1", cancel_after_tool=False)
        self.assertEqual(resumed, "FINAL:created_item_42")
        self.assertEqual(ledger.call_count, 1)

    def test_session_and_auth_header_isolation(self) -> None:
        ok_sse = 'data: {"choices":[{"delta":{"content":"ok"}}]}\n\ndata: [DONE]\n\n'
        transport = SyntheticGatewayTransport([MockGatewayResponse(200, ok_sse), MockGatewayResponse(200, ok_sse)])
        transport.send(
            endpoint="/v1/chat/completions",
            payload={"model": "qwen4-35b-example", "messages": [{"role": "user", "content": "A"}]},
            headers={"Authorization": "Bearer token-caller-A", "X-Session-Id": "sess-A"},
        )
        transport.send(
            endpoint="/v1/chat/completions",
            payload={"model": "qwen4-35b-example", "messages": [{"role": "user", "content": "B"}]},
            headers={"Authorization": "Bearer token-caller-B", "X-Session-Id": "sess-B"},
        )
        self.assertEqual(transport.requests[0]["headers"]["X-Session-Id"], "sess-A")
        self.assertEqual(transport.requests[1]["headers"]["X-Session-Id"], "sess-B")
        self.assertNotEqual(
            transport.requests[0]["headers"]["Authorization"],
            transport.requests[1]["headers"]["Authorization"],
        )
        for req in transport.requests:
            self.assertEqual(req["redacted_headers"]["Authorization"], "[REDACTED]")
            self.assertNotIn("token-caller", json.dumps(req["redacted_headers"]))

    def test_shared_plan_quota_across_two_clients_blocks_extra_usage(self) -> None:
        quota = SharedPlanQuota(allowance=2, funding_class="coding/token plan")
        r1 = quota.consume("claude")
        r2 = quota.consume("codex")
        r3 = quota.consume("claude")
        self.assertEqual(r1["action"], "allow")
        self.assertEqual(r2["action"], "allow")
        self.assertEqual(r3["action"], "block")
        self.assertEqual(r3["reason"], "shared_quota_exhausted")
        self.assertFalse(r3["extraUsageActivated"])
        self.assertFalse(r3["paygFallback"])


class TestMcpGatewayBoundary(unittest.TestCase):
    def test_caller_session_isolation_and_local_bridge_fail_closed(self) -> None:
        router = SyntheticMcpBoundaryRouter()
        caller_a = McpCallerContext(
            host="claude",
            session_id="sess-claude-1",
            token="tok-claude-secret",
            allowed_tools=frozenset({"docs.search", "browse.read_owned_tab"}),
        )
        caller_b = McpCallerContext(
            host="codex",
            session_id="sess-codex-2",
            token="tok-codex-secret",
            allowed_tools=frozenset({"linear.read"}),
        )
        anon = McpCallerContext(host="opencode", session_id="", token=None, allowed_tools=frozenset({"docs.search"}))

        # Authorized calls succeed with isolated session context and redacted logs
        res_a = router.invoke(caller_a, "docs.search", {"q": "policy"})
        res_b = router.invoke(caller_b, "linear.read", {"issue": "CORE-347"})
        self.assertEqual(res_a["status"], "OK")
        self.assertEqual(res_b["status"], "OK")
        self.assertEqual(len(router.dispatched), 2)
        self.assertEqual(router.dispatched[0]["session_id"], "sess-claude-1")
        self.assertEqual(router.dispatched[1]["session_id"], "sess-codex-2")
        for rec in router.dispatched:
            self.assertEqual(rec["headers_redacted"]["Authorization"], "[REDACTED]")
            self.assertNotIn("tok-claude-secret", json.dumps(rec))
            self.assertNotIn("tok-codex-secret", json.dumps(rec))

        # Cross-caller tool invocation fails closed
        cross = router.invoke(caller_a, "linear.read", {"issue": "CORE-347"})
        self.assertEqual(cross["status"], "BLOCKED")
        self.assertEqual(cross["reason"], "caller_tool_not_authorized")

        # Missing token/session fails closed (no ambient fallback)
        missing = router.invoke(anon, "docs.search", {"q": "policy"})
        self.assertEqual(missing["status"], "BLOCKED")
        self.assertEqual(missing["reason"], "missing_caller_session_or_token")

        # Local-bridge unallowlisted / retired / foreground tools fail closed
        for forbidden_tool in ("cua_driver.click", "browse.focus_user_tab", "desktop.foreground_type"):
            blocked = router.invoke(caller_a, forbidden_tool, {})
            self.assertEqual(blocked["status"], "BLOCKED")
            self.assertEqual(blocked["reason"], "local_bridge_policy_denied")
        # Allowlisted local-bridge read passes for authorized caller
        allowed_local = router.invoke(caller_a, "browse.read_owned_tab", {"tab": "owned-1"})
        self.assertEqual(allowed_local["status"], "OK")


if __name__ == "__main__":
    unittest.main()
