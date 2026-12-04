// ignore_for_file: subtype_of_sealed_class
// A minimal stand-in for Firestore, used only by screen previews. It serves a
// fixed list of documents for any collection named "messages" and silently
// accepts writes. Nothing here talks to Firebase.
import 'package:cloud_firestore/cloud_firestore.dart';

class FakeFirestore implements FirebaseFirestore {
  FakeFirestore({
    this.messages = const <Map<String, dynamic>>[],
    this.documents = const <String, Map<String, dynamic>>{},
  });

  final List<Map<String, dynamic>> messages;

  /// Fixed document contents by full path, e.g. `calls/c1`.
  final Map<String, Map<String, dynamic>> documents;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      FakeQuery(this, path);

  @override
  WriteBatch batch() => FakeBatch();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Acts as both a collection and any query built from it: every filter or
/// ordering call returns the same object.
class FakeQuery implements CollectionReference<Map<String, dynamic>> {
  FakeQuery(this.db, this.path);

  final FakeFirestore db;

  @override
  final String path;

  @override
  String get id => path.split('/').last;

  List<FakeDocSnapshot> get _docs {
    if (id != 'messages') return const <FakeDocSnapshot>[];
    return [
      for (final (i, data) in db.messages.indexed)
        FakeDocSnapshot(FakeDoc(db, '$path/m$i'), data),
    ];
  }

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      FakeDoc(db, '${this.path}/${path ?? 'new'}');

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) =>
      Stream<QuerySnapshot<Map<String, dynamic>>>.value(
        FakeQuerySnapshot(_docs),
      );

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get(
          [GetOptions? options]) async =>
      FakeQuerySnapshot(_docs);

  @override
  Future<DocumentReference<Map<String, dynamic>>> add(
    Map<String, dynamic> data,
  ) async =>
      doc();

  // orderBy / where / limit / limitToLast / startAfter ... all return this.
  @override
  dynamic noSuchMethod(Invocation invocation) => this;
}

class FakeDoc implements DocumentReference<Map<String, dynamic>> {
  FakeDoc(this.db, this.path);

  final FakeFirestore db;

  @override
  final String path;

  @override
  String get id => path.split('/').last;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      FakeQuery(db, '$path/$collectionPath');

  Map<String, dynamic> get _data =>
      db.documents[path] ?? const <String, dynamic>{};

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) =>
      Stream<DocumentSnapshot<Map<String, dynamic>>>.value(
        FakeDocSnapshot(this, _data),
      );

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async =>
      FakeDocSnapshot(this, _data);

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {}

  @override
  Future<void> update(Map<Object, Object?> data) async {}

  @override
  Future<void> delete() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeDocSnapshot implements QueryDocumentSnapshot<Map<String, dynamic>> {
  FakeDocSnapshot(this.reference, this._data);

  @override
  final DocumentReference<Map<String, dynamic>> reference;
  final Map<String, dynamic> _data;

  @override
  String get id => reference.id;

  @override
  bool get exists => true;

  @override
  Map<String, dynamic> data() => _data;

  @override
  dynamic get(Object field) => _data[field];

  @override
  dynamic operator [](Object field) => _data[field];

  @override
  SnapshotMetadata get metadata => FakeMetadata();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeQuerySnapshot implements QuerySnapshot<Map<String, dynamic>> {
  FakeQuerySnapshot(this._docs);

  final List<FakeDocSnapshot> _docs;

  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => _docs;

  @override
  int get size => _docs.length;

  @override
  List<DocumentChange<Map<String, dynamic>>> get docChanges => const [];

  @override
  SnapshotMetadata get metadata => FakeMetadata();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeMetadata implements SnapshotMetadata {
  @override
  bool get hasPendingWrites => false;

  @override
  bool get isFromCache => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeBatch implements WriteBatch {
  @override
  Future<void> commit() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
