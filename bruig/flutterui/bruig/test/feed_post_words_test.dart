import 'package:bruig/models/feed.dart';
import 'package:flutter_test/flutter_test.dart';

// feed_post_words_test.dart is what the Feed keeps of every post at start:
// its words, each embed's inline data left out (withoutEmbedData), so the
// pictures of the whole feed are not held in memory (the owner, 2026-12-10: ~200
// MB of post text at launch, one Decred Journal alone a megabyte). A post is
// shown from its full content, read again when shown.

void main() {
  var picture = "A" * 4000;
  var post = "## Decred Journal\n\nSome words.\n\n"
      "--embed[type=image/jpeg,alt=The%20chart,data=$picture]--\n\n"
      "More words.";

  test("the data goes, the embed's type, alt and place stay", () {
    var words = withoutEmbedData(post);
    expect(words.length, lessThan(200));
    expect(words, contains("--embed[type=image/jpeg,alt=The%20chart,data=]--"));
    expect(words, contains("Some words."));
    expect(words, contains("More words."));
  });

  test("words alone, and short data, are left as they are", () {
    expect(withoutEmbedData("Just words."), "Just words.");
    const placeholder = "--embed[type=image/png,data=[content abcdef123456]]--";
    expect(withoutEmbedData(placeholder), placeholder,
        reason: "a composer's stand-in is not a picture's data");
    const tiny = "--embed[type=text/plain,data=SGk=]--";
    expect(withoutEmbedData(tiny), tiny);
  });

  test("every embed in a post loses its data", () {
    var two = "$post\n\n--embed[type=image/png,data=${"B" * 500}]--";
    var words = withoutEmbedData(two);
    expect(words.contains("AAAA"), isFalse);
    expect(words.contains("BBBB"), isFalse);
    expect(RegExp("--embed").allMatches(words).length, 2);
  });
}
