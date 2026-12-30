# Copyright Motia LLC and/or licensed to Motia LLC under one or more
# contributor license agreements. Licensed under the Apache License 2.0.
# See LICENSE file for details.
"""Error types for the iii Mojo SDK."""

from std.collections import Optional


struct IIIError(Copyable, Movable, Writable):
    """Structured error returned by SDK operations or wire frames."""

    var code: String
    var message: String
    var stacktrace: Optional[String]

    def __init__(
        out self,
        code: String,
        message: String,
        stacktrace: Optional[String] = None,
    ):
        self.code = code
        self.message = message
        self.stacktrace = stacktrace

    def write_to[W: Writer](self, mut writer: W):
        if self.code.byte_length() > 0:
            writer.write(self.code, ": ", self.message)
        else:
            writer.write(self.message)

    def __str__(self) -> String:
        if self.code.byte_length() > 0:
            return self.code + ": " + self.message
        return self.message


struct ObserveRejection(Copyable, Movable, Writable):
    """Structured rejection thrown from an `on_observer_added` hook."""

    var code: String
    var message: String

    def __init__(out self, code: String, message: String):
        self.code = code
        self.message = message

    def to_iii_error(self) -> IIIError:
        return IIIError(self.code, self.message)

    def write_to[W: Writer](self, mut writer: W):
        writer.write(self.code, ": ", self.message)
