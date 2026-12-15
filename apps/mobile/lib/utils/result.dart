/// Represents the outcome of a fallible operation without throwing across layer
/// boundaries.
sealed class Result<T> {
  /// Creates a [Result] instance.
  const Result();

  /// Wraps a successful [value] in an [Ok] result.
  const factory Result.ok(T value) = Ok<T>;

  /// Wraps a failure [error] in an [Error] result.
  const factory Result.error(Exception error) = Error<T>;
}

/// Successful [Result] variant carrying [value].
final class const Ok<T>(
  /// The resolved payload produced by the operation.
  final T value,
) extends Result<T> {
  /// Creates an [Ok] result with [value].
  this;
}

/// Failed [Result] variant carrying an [Exception].
final class const Error<T>(
  /// The exception describing why the operation failed.
  final Exception error,
) extends Result<T> {
  /// Creates an [Error] result with [error].
  this;
}
