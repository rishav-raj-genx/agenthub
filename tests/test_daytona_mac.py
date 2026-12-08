"""Offline Mac shutdown checks; no SDK installation, credentials or cloud calls."""
import contextlib
import importlib.util
import io
from pathlib import Path
import sys
from types import ModuleType, SimpleNamespace
import unittest
from unittest.mock import Mock, patch


# The helper imports the optional SDK at startup. Supply only its import names;
# every provider operation below uses synthetic fixtures.
sdk = ModuleType("daytona")
sdk.Daytona = Mock(side_effect=AssertionError("No live Daytona client allowed"))
sdk_v2 = ModuleType("daytona.v2")
sdk_v2.DISABLED = object()
sdk_v2.MacosResources = Mock()
spec = importlib.util.spec_from_file_location(
    "daytona_mac", Path(__file__).resolve().parents[1] / "scripts/daytona_mac.py"
)
helper = importlib.util.module_from_spec(spec)
with patch.dict(sys.modules, {"daytona": sdk, "daytona.v2": sdk_v2}):
    spec.loader.exec_module(helper)


class DaytonaMacStopTests(unittest.TestCase):
    def setUp(self):
        self.reservation = SimpleNamespace(id="reservation-test", status="active", auto_renew=True)
        self.renewal_readback = SimpleNamespace(id="reservation-test", status="active", auto_renew=False)
        self.boxes = [
            SimpleNamespace(
                id=f"box-{index}", name=f"build-{index}", state="started",
                reservation_id="reservation-test", labels={}, stop=Mock(),
            )
            for index in (1, 2)
        ]
        self.final_states = {box.id: "stopped" for box in self.boxes}
        self.readback_errors = {}

        def get_box(box_id):
            box = next(item for item in self.boxes if item.id == box_id)
            # Before mutation, confirm_reservation sees the original record.
            # Afterwards, return independent provider state, not the stale list
            # object or the stop call's return value.
            if not box.stop.called:
                return box
            if box_id in self.readback_errors:
                raise self.readback_errors[box_id]
            return SimpleNamespace(
                id=box.id, name=box.name, state=self.final_states[box_id],
                reservation_id=box.reservation_id, labels=box.labels,
            )

        self.provider = SimpleNamespace(
            v2=SimpleNamespace(
                reservations=SimpleNamespace(
                    get=Mock(side_effect=[self.reservation, self.renewal_readback]),
                    update=Mock(),
                ),
                get=Mock(side_effect=get_box),
                iter=Mock(return_value=self.boxes),
                current_api_key=Mock(return_value=SimpleNamespace(
                    name="synthetic", project_id="project-test",
                    context=SimpleNamespace(org_name="test-org"),
                )),
            )
        )

    def invoke(self):
        stdout, stderr = io.StringIO(), io.StringIO()
        settings = ("test-region", "test-model", "reservation-test",
                    [box.name for box in self.boxes], None, {})
        with patch.object(sys, "argv", ["daytona_mac.py", "stop"]), \
                patch.dict("os.environ", {"DAYTONA_MAC_ORG": "test-org"}, clear=True), \
                patch.object(helper, "settings", return_value=settings), \
                patch.object(helper, "client", return_value=self.provider), \
                contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            try:
                helper.main()
                code = 0
            except SystemExit as exc:
                code = exc.code
        return code, stdout.getvalue(), stderr.getvalue()

    def assert_all_stops_attempted(self):
        for box in self.boxes:
            box.stop.assert_called_once_with()

    def test_success_verifies_renewal_and_each_box_without_claiming_release(self):
        code, stdout, stderr = self.invoke()
        self.assertEqual(code, 0)
        self.assertEqual(stderr, "")
        self.assert_all_stops_attempted()
        self.provider.v2.reservations.update.assert_called_once_with("reservation-test", auto_renew=False)
        self.assertEqual(self.provider.v2.reservations.get.call_count, 2)
        self.assertIn("'status': 'active', 'auto_renew': False", stdout)
        for box in self.boxes:
            self.assertIn(f"stopped {box.name}", stdout)
            self.assertEqual(sum(call.args == (box.id,) for call in self.provider.v2.get.call_args_list), 2)
        self.assertIn("does not release the reservation", stdout)

    def test_renewal_update_failure_is_nonzero_and_still_stops_every_box(self):
        self.provider.v2.reservations.update.side_effect = RuntimeError("update failed")
        self.renewal_readback.auto_renew = True
        code, stdout, stderr = self.invoke()
        self.assertEqual(code, 1)
        self.assert_all_stops_attempted()
        self.assertIn("auto_renew disable FAILED", stderr)
        self.assertIn("auto_renew verification FAILED", stderr)
        self.assertNotIn("auto_renew disabled", stdout)

    def test_ambiguous_update_failure_stays_nonzero_even_if_readback_is_disabled(self):
        self.provider.v2.reservations.update.side_effect = TimeoutError("update response lost")
        code, stdout, stderr = self.invoke()
        self.assertEqual(code, 1)
        self.assert_all_stops_attempted()
        self.assertIn("auto_renew disable FAILED", stderr)
        self.assertIn("auto_renew disabled reservation-test", stdout)

    def test_accepted_update_with_renewal_still_enabled_fails(self):
        self.renewal_readback.auto_renew = True
        code, stdout, stderr = self.invoke()
        self.assertEqual(code, 1)
        self.assert_all_stops_attempted()
        self.assertIn("auto_renew verification FAILED", stderr)
        self.assertNotIn("auto_renew disabled", stdout)

    def test_failed_renewal_readback_is_nonzero_and_still_stops_every_box(self):
        self.provider.v2.reservations.get.side_effect = [self.reservation, RuntimeError("read unavailable")]
        code, stdout, stderr = self.invoke()
        self.assertEqual(code, 1)
        self.assert_all_stops_attempted()
        self.assertIn("auto_renew verification FAILED", stderr)
        self.assertNotIn("auto_renew disabled", stdout)

    def test_box_stop_failure_does_not_skip_other_boxes(self):
        self.boxes[0].stop.side_effect = RuntimeError("stop failed")
        self.final_states[self.boxes[0].id] = "started"
        code, stdout, stderr = self.invoke()
        self.assertEqual(code, 1)
        self.assert_all_stops_attempted()
        self.assertIn("stop FAILED build-1", stderr)
        self.assertIn("stop verification FAILED build-1", stderr)
        self.assertNotIn("stopped build-1", stdout)
        self.assertIn("stopped build-2", stdout)

    def test_pending_stop_is_not_reported_as_stopped(self):
        self.final_states[self.boxes[0].id] = "stopping"
        code, stdout, stderr = self.invoke()
        self.assertEqual(code, 1)
        self.assert_all_stops_attempted()
        self.assertIn("stop PENDING build-1 state stopping", stderr)
        self.assertNotIn("stop verification FAILED build-1", stderr)
        self.assertIn("'state': 'stopping'", stdout)
        self.assertNotIn("stopped build-1", stdout)

    def test_failed_box_readback_does_not_skip_other_boxes(self):
        self.readback_errors[self.boxes[0].id] = RuntimeError("read unavailable")
        code, stdout, stderr = self.invoke()
        self.assertEqual(code, 1)
        self.assert_all_stops_attempted()
        self.assertIn("stop verification FAILED build-1", stderr)
        self.assertNotIn("stopped build-1", stdout)
        self.assertIn("stopped build-2", stdout)

    def test_already_stopped_box_is_verified_without_another_stop(self):
        self.boxes[0].state = "stopped"
        code, stdout, stderr = self.invoke()
        self.assertEqual(code, 0)
        self.assertEqual(stderr, "")
        self.boxes[0].stop.assert_not_called()
        self.boxes[1].stop.assert_called_once_with()
        self.assertIn("stopped build-1", stdout)


if __name__ == "__main__":
    unittest.main()
