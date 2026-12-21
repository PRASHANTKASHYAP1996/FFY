import 'package:flutter_test/flutter_test.dart';
import 'package:friendify/shared/models/social_post_model.dart';

void main() {
  test('text-only posts are read; posts with no photo and no words are not',
      () {
    final thought = SocialPostModel.fromMap(
      {'postId': 'p1', 'ownerId': 'u1', 'caption': 'Breathing helps.'},
      fallbackId: '',
    );
    expect(thought, isNotNull);
    expect(thought!.imageURL, '');
    expect(
        SocialPostModel.fromMap({'postId': 'p2', 'ownerId': 'u1'},
            fallbackId: ''),
        isNull);
  });
}
