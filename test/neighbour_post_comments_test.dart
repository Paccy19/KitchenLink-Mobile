import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/neighbour/neighbour_api.dart';
import 'package:kitchenlink_mobile/neighbour/neighbour_screen.dart';

/// Comments on My Neighbour posts (the website's PostComments): anyone
/// comments, anyone replies, the poster shows as "Author", and "Message"
/// opens a chat with the commenter.
Future<void> settle(WidgetTester tester, [int frames = 10]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  testWidgets('comment, reply, see "Author", message a commenter, delete', (tester) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const poster = {'handle': 'nposter', 'display_name': 'Aline Poster', 'online': false};
    const me = {'handle': 'nme', 'display_name': 'Eric Me', 'online': true};
    final comments = <Map<String, dynamic>>[
      {'id': 'c1', 'parent_id': null, 'body': 'I can help tomorrow', 'author': {'handle': 'nfix', 'display_name': 'Gilbert Fixer'}, 'mine': false, 'by_post_author': false, 'can_delete': false, 'created_at': '2026-12-29T08:00:00Z'},
    ];
    final replies = <String, List<Map<String, dynamic>>>{'c1': [
      {'id': 'r1', 'parent_id': 'c1', 'body': 'Thank you!', 'author': poster, 'mine': false, 'by_post_author': true, 'can_delete': false, 'created_at': '2026-12-29T08:05:00Z'},
    ]};
    final sent = <Map<String, dynamic>>[];
    final opened = <String>[];
    final deleted = <String>[];
    var seq = 0;
    int count() => comments.length + replies.values.fold(0, (n, l) => n + l.length);
    final client = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (request.method == 'GET' && path == '/neighbour/posts') {
        return _json({'posts': [{'id': 'p1', 'body': 'Who can fix a door lock?', 'service': '', 'media': null, 'author': poster, 'mine': false, 'comment_count': count(), 'created_at': '2026-12-29T07:00:00Z'}], 'meta': {'page': 1, 'limit': 20, 'total': 1}});
      }
      if (request.method == 'GET' && path == '/neighbour/posts/p1/comments') {
        return _json({'comments': [for (final c in comments) {...c, 'replies': replies[c['id']] ?? [], 'reply_count': (replies[c['id']] ?? []).length}], 'comment_count': count(), 'meta': {'page': 1, 'limit': 20, 'total': comments.length}});
      }
      if (request.method == 'POST' && path == '/neighbour/posts/p1/comments') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sent.add(body);
        final comment = {'id': 'n${++seq}', 'parent_id': body['parent_id'], 'body': body['body'], 'author': me, 'mine': true, 'by_post_author': false, 'can_delete': true, 'created_at': '2026-12-29T09:00:00Z'};
        if (body['parent_id'] == null) {
          comments.add(comment);
        } else {
          replies.putIfAbsent('${body['parent_id']}', () => []).add(comment);
        }
        return _json({'comment': comment}, 201);
      }
      if (request.method == 'DELETE' && path.startsWith('/neighbour/posts/p1/comments/')) {
        final id = path.split('/').last;
        deleted.add(id);
        comments.removeWhere((c) => c['id'] == id);
        replies.remove(id);
        return _json({'deleted': true});
      }
      if (request.method == 'POST' && path == '/neighbour/conversations') {
        opened.add('${(jsonDecode(request.body) as Map)['handle']}');
        return _json({'conversation': {'id': 'chat1'}});
      }
      return _json({});
    });

    final chats = <String>[];
    await http.runWithClient(() async {
      final api = NeighbourApi(ApiClient(baseUrl: 'http://test/api/v1')..token = 't');
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: NbPostsFeed(api: api, onOpened: (id) async => chats.add(id)))));
      await settle(tester);
      expect(find.text('2 comments'), findsOneWidget);

      // Open the comments: the thread, with the poster's reply marked "Author".
      await tester.tap(find.byKey(const ValueKey('post-comments-p1')));
      await settle(tester);
      expect(find.text('I can help tomorrow'), findsOneWidget);
      expect(find.text('Thank you!'), findsOneWidget);
      expect(find.text('Author'), findsOneWidget);

      // A new comment.
      await tester.enterText(find.byKey(const ValueKey('post-comment-field')), 'Try the market too');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('post-comment-send')));
      await settle(tester);
      expect(sent.last, {'body': 'Try the market too'});
      expect(find.text('Try the market too'), findsOneWidget);
      expect(find.text('3 comments'), findsOneWidget);

      // A reply to Gilbert's comment.
      await tester.tap(find.byKey(const ValueKey('comment-reply-c1')));
      await tester.pump();
      expect(find.text('Replying to'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('post-comment-field')), 'What time?');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('post-comment-send')));
      await settle(tester);
      expect(sent.last, {'body': 'What time?', 'parent_id': 'c1'});
      expect(find.text('Replying to'), findsNothing);

      // Message the commenter: a direct chat opens.
      await tester.tap(find.byKey(const ValueKey('comment-message-c1')));
      await settle(tester);
      expect(opened, ['nfix']);
      expect(chats, ['chat1']);
      // No "Message" on my own comment; I can delete it.
      expect(find.byKey(const ValueKey('comment-message-n1')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('comment-delete-n1')));
      await settle(tester, 5);
      await tester.tap(find.text('Delete').last);
      await settle(tester);
      expect(deleted, ['n1']);
      expect(find.text('Try the market too'), findsNothing);
    }, () => client);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the author edits a post: new text and service, then "Edited"', (tester) async {
    tester.view.physicalSize = const Size(360, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var post = <String, dynamic>{'id': 'p1', 'body': 'I need a plumber', 'service': 'Plumbing', 'media': null, 'author': {'handle': 'nme', 'display_name': 'Eric Me'}, 'mine': true, 'comment_count': 0, 'edited_at': null, 'created_at': '2026-12-29T07:00:00Z'};
    final puts = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      final path = request.url.path.replaceFirst('/api/v1', '');
      if (request.method == 'GET' && path == '/neighbour/posts') return _json({'posts': [post], 'meta': {'page': 1, 'limit': 20, 'total': 1}});
      if (request.method == 'PUT' && path == '/neighbour/posts/p1') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        puts.add(body);
        post = {...post, ...body, 'edited_at': '2026-12-29T10:00:00Z'};
        return _json({'post': post});
      }
      return _json({});
    });
    await http.runWithClient(() async {
      final api = NeighbourApi(ApiClient(baseUrl: 'http://test/api/v1')..token = 't');
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: NbPostsFeed(api: api, onOpened: (_) async {}))));
      await settle(tester);
      expect(find.textContaining('Edited'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('post-edit-p1')));
      await settle(tester);
      expect(find.text('Edit post'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('post-edit-body')), 'I need an electrician');
      await tester.enterText(find.byKey(const ValueKey('post-edit-service')), 'Electrician');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('post-edit-save')));
      await settle(tester);
      expect(puts.single, {'body': 'I need an electrician', 'service': 'Electrician'});
      expect(find.text('Edit post'), findsNothing);
      expect(find.text('I need an electrician'), findsOneWidget);
      expect(find.textContaining('Edited'), findsOneWidget);
    }, () => client);
    await tester.pumpWidget(const SizedBox());
  });
}
