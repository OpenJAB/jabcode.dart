/// General return codes for JabCode operations.
enum JabReturn {
  success(0),
  failure(-1);

  final int code;
  JabReturn(this.code);
}

/// Exception class for JabReturn errors.
class JabReturnException implements Exception {
  final JabReturn returnCode;
  final String message;

  JabReturnException(this.message, [this.returnCode = .failure]);

  @override
  String toString() {
    return "JabReturnException: ${returnCode.name} (${returnCode.code}): $message";
  }
}
