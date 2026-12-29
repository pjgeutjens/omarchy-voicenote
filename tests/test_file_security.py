import importlib.util
import os
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).parents[1]
spec = importlib.util.spec_from_file_location(
    "voice_notes_files", ROOT / "bin/voice_notes_files.py"
)
files = importlib.util.module_from_spec(spec)
spec.loader.exec_module(files)


class FileSecurityTests(unittest.TestCase):
    def test_new_transcript_is_private_even_with_permissive_umask(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "notes"
            previous = os.umask(0)
            try:
                with files.target_file(str(path), create=True, writable=True):
                    pass
            finally:
                os.umask(previous)
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)

    def test_existing_shared_transcript_is_private_before_append(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target, payload = root / "notes", root / "payload"
            target.write_text("old note\n")
            target.chmod(0o644)
            payload.write_text("new private note\n")
            real_write = os.write

            def inspect_write(descriptor, data):
                self.assertEqual(os.fstat(descriptor).st_mode & 0o777, 0o600)
                return real_write(descriptor, data)

            with mock.patch.object(os, "write", side_effect=inspect_write):
                files.append_payload(str(payload), str(target))
            self.assertEqual(target.stat().st_mode & 0o777, 0o600)
            self.assertEqual(target.read_text(), "old note\nnew private note\n")

    def test_failed_privacy_repair_prevents_append(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target, payload = root / "notes", root / "payload"
            target.write_text("unchanged")
            target.chmod(0o644)
            payload.write_text("private")
            with mock.patch.object(os, "fchmod", side_effect=PermissionError):
                with self.assertRaises(PermissionError):
                    files.append_payload(str(payload), str(target))
            self.assertEqual(target.read_text(), "unchanged")

    def test_symlink_and_parent_symlink_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            victim = root / "victim"
            victim.write_text("unchanged")
            (root / "link").symlink_to(victim)
            with (
                self.assertRaises(OSError),
                files.target_file(str(root / "link"), writable=True),
            ):
                pass
            (root / "parent").symlink_to(root, target_is_directory=True)
            with (
                self.assertRaises(OSError),
                files.target_file(str(root / "parent/victim"), writable=True),
            ):
                pass
            self.assertEqual(victim.read_text(), "unchanged")

    def test_path_replacement_does_not_redirect_open_descriptor(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target, victim = root / "target", root / "victim"
            target.write_text("note")
            victim.write_text("unchanged")
            with files.target_file(str(target), writable=True) as descriptor:
                target.rename(root / "held")
                target.symlink_to(victim)
                os.write(descriptor, b" added")
            self.assertEqual((root / "held").read_text(), "note added")
            self.assertEqual(victim.read_text(), "unchanged")

    def test_installer_never_overwrites_a_command_created_after_preflight(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            destination = root / "commands"
            destination.mkdir(mode=0o700)
            original = os.symlink

            def race(source, name, **kwargs):
                (destination / name).write_text("concurrent command")
                return original(source, name, **kwargs)

            with mock.patch.object(os, "symlink", side_effect=race):
                with self.assertRaises(FileExistsError):
                    files.install_links(str(root), str(destination))
            self.assertEqual(
                (destination / "voice-notes").read_text(), "concurrent command"
            )

    def test_installer_rejects_symlinked_ancestor_before_creating_directories(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "real").mkdir()
            (root / "link").symlink_to(root / "real", target_is_directory=True)
            with self.assertRaises(OSError):
                files.install_links(str(root), str(root / "link/new/bin"))
            self.assertFalse((root / "real/new").exists())

    def runtime(self, directory, status="transcribing"):
        root = Path(directory)
        state = root / "state/voice-notes"
        (state / "captures").mkdir(parents=True, mode=0o700)
        fake = root / "bin"
        fake.mkdir()
        voxtype = fake / "voxtype"
        voxtype.write_text(
            "#!/bin/sh\n"
            + (
                "sleep 60\n"
                if status == "hang"
                else 'printf \'{"class":"transcribing"}\\n\'\n'
            )
        )
        voxtype.chmod(0o700)
        env = os.environ.copy()
        env.update(
            XDG_STATE_HOME=str(root / "state"),
            PATH=str(fake) + ":" + env["PATH"],
            VOICE_NOTES_CALL_TIMEOUT="0.1",
            VOICE_NOTES_FINALIZE_TIMEOUT="0.3",
        )
        return root, state, env

    def test_transcript_preview_never_enters_jq_process_arguments(self):
        with tempfile.TemporaryDirectory() as directory:
            root, state, env = self.runtime(directory)
            target = root / "notes"
            target.write_text("PRIVATE_SENTINEL_TRANSCRIPT\n")
            (state / "target").write_text(str(target))
            real_jq = subprocess.check_output(["which", "jq"], text=True).strip()
            spy = root / "bin/jq"
            log = root / "argv-log"
            spy.write_text(
                f'#!{sys.executable}\nimport json,os,sys\nwith open({str(log)!r}, "a") as f: f.write(json.dumps(sys.argv[1:])+"\\n")\nos.execv({real_jq!r}, [{real_jq!r}]+sys.argv[1:])\n'
            )
            spy.chmod(0o700)
            result = subprocess.run(
                [str(ROOT / "bin/voice-notes"), "state", "5"],
                env=env,
                capture_output=True,
                text=True,
                timeout=5,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("PRIVATE_SENTINEL_TRANSCRIPT", result.stdout)
            self.assertNotIn("PRIVATE_SENTINEL_TRANSCRIPT", log.read_text())

    def test_finalizer_deadline_retains_capture_and_clears_busy_state(self):
        with tempfile.TemporaryDirectory() as directory:
            root, state, env = self.runtime(directory)
            capture = state / "captures/capture.TEST.txt"
            capture.write_text("private capture")
            Path(str(capture) + ".target").write_text(str(root / "notes"))
            Path(str(capture) + ".template").write_text("{text}")
            (state / "processing").write_text("1\n")
            started = time.monotonic()
            result = subprocess.run(
                [str(ROOT / "bin/voice-notes"), "finalize", str(capture)],
                env=env,
                capture_output=True,
                timeout=4,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertLess(time.monotonic() - started, 3)
            self.assertTrue(capture.exists())
            self.assertEqual((state / "processing").read_text().strip(), "0")
            self.assertEqual((state / "phase").read_text().strip(), "error")

    def test_stalled_stop_is_bounded_and_capture_retained(self):
        with tempfile.TemporaryDirectory() as directory:
            root, state, env = self.runtime(directory, status="hang")
            capture = state / "captures/capture.TEST.txt"
            capture.write_text("private capture")
            (state / "active-capture").write_text(str(capture))
            (state / "recording").write_text("1\n")
            result = subprocess.run(
                [str(ROOT / "bin/voice-notes"), "record", "stop"],
                env=env,
                capture_output=True,
                timeout=4,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertTrue(capture.exists())
            self.assertEqual((state / "recording").read_text().strip(), "0")


if __name__ == "__main__":
    unittest.main()
