"""Descriptor-bound file operations for Voice Notes (no transcript in argv)."""

from __future__ import annotations

import contextlib
import os
import stat
import sys
from pathlib import Path


@contextlib.contextmanager
def parent_directory(path: str, *, create_parents: bool = False):
    absolute = Path(os.path.abspath(path))
    directory = os.open("/", os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        for part in absolute.parent.parts[1:]:
            try:
                child = os.open(
                    part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=directory
                )
            except FileNotFoundError:
                if not create_parents:
                    raise
                os.mkdir(part, mode=0o700, dir_fd=directory)
                child = os.open(
                    part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=directory
                )
            os.close(directory)
            directory = child
        yield directory, absolute.name
    finally:
        os.close(directory)


@contextlib.contextmanager
def target_file(path: str, *, create: bool = False, writable: bool = False):
    with parent_directory(path) as (directory, name):
        flags = (
            (os.O_RDWR | os.O_APPEND if writable else os.O_RDONLY)
            | os.O_NOFOLLOW
            | os.O_NONBLOCK
        )
        if create:
            try:
                descriptor = os.open(
                    name, flags | os.O_CREAT | os.O_EXCL, 0o600, dir_fd=directory
                )
            except FileExistsError:
                descriptor = os.open(name, flags, dir_fd=directory)
        else:
            descriptor = os.open(name, flags, dir_fd=directory)
        try:
            info = os.fstat(descriptor)
            if (
                not stat.S_ISREG(info.st_mode)
                or info.st_uid != os.getuid()
                or info.st_nlink != 1
            ):
                raise ValueError("target must be a user-owned regular file")
            if writable:
                # Upgrade legacy transcripts through the validated descriptor,
                # before reading or appending any new dictated content.
                os.fchmod(descriptor, 0o600)
                if stat.S_IMODE(os.fstat(descriptor).st_mode) != 0o600:
                    raise PermissionError("target must be private before writing")
            yield descriptor
        finally:
            os.close(descriptor)


def append_payload(payload: str, target: str) -> None:
    with (
        target_file(payload) as source,
        target_file(target, create=True, writable=True) as destination,
    ):
        end = os.lseek(destination, 0, os.SEEK_END)
        if end:
            os.lseek(destination, end - 1, os.SEEK_SET)
            prefix = b"" if os.read(destination, 1) == b"\n" else b"\n"
        else:
            prefix = b""
        os.lseek(destination, 0, os.SEEK_END)
        if prefix:
            os.write(destination, prefix)
        while data := os.read(source, 65536):
            view = memoryview(data)
            while view:
                view = view[os.write(destination, view) :]
        os.fsync(destination)


def install_links(plugin_root: str, bin_directory: str) -> None:
    with parent_directory(
        os.path.join(bin_directory, "voice-notes"), create_parents=True
    ) as (directory, _):
        info = os.fstat(directory)
        if info.st_uid != os.getuid() or info.st_mode & 0o022:
            raise ValueError(
                "CLI directory must be user-owned and not writable by others"
            )
        names = ("voice-notes", "live-edit")
        for name in names:
            source = str(Path(plugin_root) / "bin" / name)
            try:
                same = os.readlink(name, dir_fd=directory) == source
            except OSError:
                same = False
            if same:
                continue
            try:
                os.stat(name, dir_fd=directory, follow_symlinks=False)
            except FileNotFoundError:
                pass
            else:
                raise FileExistsError(
                    "command exists; move it manually before installing: " + name
                )
        for name in names:
            source = str(Path(plugin_root) / "bin" / name)
            try:
                if os.readlink(name, dir_fd=directory) == source:
                    continue
            except OSError:
                pass
            # symlink creation fails atomically if *any* entry appeared after
            # preflight. Existing commands are never moved or overwritten.
            os.symlink(source, name, dir_fd=directory)


def main():
    mode, *args = sys.argv[1:]
    if mode == "create":
        with target_file(args[0], create=True, writable=True):
            pass
    elif mode == "append":
        append_payload(*args)
    elif mode == "recent":
        count = int(args[1])
        if not 1 <= count <= 50:
            raise ValueError("invalid recent-note count")
        try:
            with target_file(args[0]) as descriptor:
                size = os.fstat(descriptor).st_size
                os.lseek(descriptor, max(0, size - 65536), os.SEEK_SET)
                data = os.read(descriptor, 65536)
        except FileNotFoundError:
            return
        if size > 65536:
            pieces = data.split(b"\n", 1)
            if len(pieces) == 1 or not pieces[1]:
                sys.stdout.buffer.write(
                    b"[Latest note omitted: exceeds preview limit]\n"
                )
                return
            data = pieces[1]
        for line in data.splitlines()[-count:]:
            sys.stdout.buffer.write(
                line[:4096] + (b"... [truncated]" if len(line) > 4096 else b"") + b"\n"
            )
    elif mode == "stream":
        with target_file(args[0]) as descriptor:
            remaining = 16 * 1024 * 1024
            if os.fstat(descriptor).st_size > remaining:
                raise ValueError("capture exceeds 16 MiB")
            while data := os.read(descriptor, min(65536, remaining + 1)):
                remaining -= len(data)
                if remaining < 0:
                    raise ValueError("capture exceeds 16 MiB")
                sys.stdout.buffer.write(data)
    elif mode == "write-new":
        with parent_directory(args[0]) as (directory, name):
            descriptor = os.open(
                name,
                os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW,
                0o600,
                dir_fd=directory,
            )
            with os.fdopen(descriptor, "wb") as stream:
                remaining = 16 * 1024 * 1024
                while data := sys.stdin.buffer.read(min(65536, remaining + 1)):
                    remaining -= len(data)
                    if remaining < 0:
                        raise ValueError("formatted capture exceeds 16 MiB")
                    stream.write(data)
                stream.flush()
                os.fsync(stream.fileno())
    elif mode == "install-cli":
        install_links(*args)
    else:
        raise ValueError("unknown file operation")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as error:
        print(
            "voice-notes: secure file operation failed: " + str(error), file=sys.stderr
        )
        raise SystemExit(1)
