import 'package:bruig/plugin_system/canvas/model/canvas_cues.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_word_cues_follow_test.dart is a word's cue following its word
// when the voice is heard again (wordCueMoves): a line re-recorded, each
// cue made on a word goes to the same word in the new take -- the second
// "key" to the second "key" -- and what is tied to it with it (moveCue).
// From the owner's crypto video report, 2026-12-09: "cues follow the voice".

SpokenWord _w(String text, int frame) =>
    SpokenWord(text: text, frame: frame, end: frame + 8, from: "voice:v");

void main() {
  var was = [
    _w("The", 10),
    _w("key", 20),
    _w("is", 30),
    _w("broken.", 40),
    _w("Key", 60),
  ];
  // Said slower: everything later, "broken" with no stop.
  var now = [
    _w("The", 12),
    _w("key", 26),
    _w("is", 40),
    _w("broken", 52),
    _w("key", 80),
  ];

  test("each word's cue to its word, the same time over", () {
    var moves = wordCueMoves(const [
      TimelineCue(id: "a", name: "key", frame: 20),
      TimelineCue(id: "b", name: "Key", frame: 60),
      TimelineCue(id: "c", name: "broken", frame: 40),
    ], was, now);
    expect(moves, {"a": 26, "b": 80, "c": 52});
  });

  test("a cue on no word, or a word no longer said, stays", () {
    var moves = wordCueMoves(
        const [
          TimelineCue(id: "free", frame: 15),
          TimelineCue(id: "gone", name: "is", frame: 30),
        ],
        was,
        [
          for (var w in now)
            if (w.text != "is") w
        ]);
    expect(moves, isEmpty);
  });

  test("said fewer times now, to the nearest saying", () {
    var moves = wordCueMoves(
        const [
          TimelineCue(id: "b", frame: 60),
        ],
        was,
        [
          _w("key", 26),
        ]);
    expect(moves, {"b": 26});
  });
}
