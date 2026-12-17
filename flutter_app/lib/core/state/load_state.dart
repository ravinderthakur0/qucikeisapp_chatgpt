sealed class LoadState<T> {
  const LoadState();

  T? get value => switch (this) {
    DataReady<T>(:final T data) => data,
    Loading<T>(:final T? previous) => previous,
    LoadFailed<T>(:final T? previous) => previous,
    NotLoaded<T>() => null,
  };
}

final class NotLoaded<T> extends LoadState<T> {
  const NotLoaded();
}

final class Loading<T> extends LoadState<T> {
  const Loading([this.previous]);

  final T? previous;
}

final class DataReady<T> extends LoadState<T> {
  const DataReady(this.data);

  final T data;
}

final class LoadFailed<T> extends LoadState<T> {
  const LoadFailed(this.message, [this.previous]);

  final String message;
  final T? previous;
}
