import 'dart:convert';

import 'package:bruig/plugin_system/canvas/model/canvas_document.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_element.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_geometry.dart';
import 'package:bruig/plugin_system/canvas/model/canvas_scene.dart';
import 'package:bruig/plugin_system/canvas/model/elements/image_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/line_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/stroke.dart';
import 'package:bruig/plugin_system/canvas/model/elements/path_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/shape_element.dart';
import 'package:bruig/plugin_system/canvas/model/elements/text_element.dart';
import 'package:bruig/plugin_system/canvas/model/text_spec.dart';
import 'package:bruig/plugin_system/canvas/model/responsive_layout.dart';
import 'package:bruig/plugin_system/canvas/ui/canvas_controller.dart';
import 'package:flutter_test/flutter_test.dart';

// canvas_responsive_test.dart is one design laid out for several shapes.
//
// The bargain: the elements are one set -- the same words, the same colours,
// the same arrivals -- and each carries a place and a size per shape. The
// shape being looked at is live on the element, so nothing downstream had to
// change; the others are put away in its layouts. What these pin is that
// switching back and forth loses nothing, that the first visit to a shape is
// seeded rather than empty, and that the two halves of "one design" stay
// joined.

/// _Let is a small "and then" for reading a chain of document changes.
extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

void main() {
  CanvasSize sizeOf(CanvasRatio ratio) => CanvasSize(ratio: ratio, width: 1000);

  CanvasDocument documentAt(CanvasRatio ratio) => CanvasDocument(
        size: sizeOf(ratio),
        elements: [
          ShapeElement(const ElementBase(
              id: "s", x: 100, y: 50, width: 400, height: 200)),
        ],
      );

  ShapeElement shapeIn(CanvasDocument d) => d.elements.single as ShapeElement;

  group("switching shape", () {
    test("keeps the shape being left, and seeds the one being opened", () {
      // 1000x1250 (4:5) to 1000x562 (16:9). The page kept its width and lost
      // more than half its height, so the design is carried at that share --
      // it looks like itself, smaller, rather than filling a page it was not
      // laid out for.
      var tall = documentAt(CanvasRatio.feedAd);
      var wide = tall.forShape(sizeOf(CanvasRatio.wide));
      var by =
          sizeOf(CanvasRatio.wide).height / sizeOf(CanvasRatio.feedAd).height;

      expect(shapeIn(wide).width, closeTo(400 * by, 1));
      expect(shapeIn(wide).height, closeTo(200 * by, 1));
      // And where it sat: its middle was a fifth of the way down the tall
      // page, so it is a fifth of the way down the wide one.
      var middle = shapeIn(wide).y + shapeIn(wide).height / 2;
      expect(
          middle / sizeOf(CanvasRatio.wide).height, closeTo(150 / 1250, 0.02));
      expect(shapeIn(wide).base.layouts.keys, contains("feedAd"),
          reason: "and the 4:5 is put away, not thrown away");
    });

    test("and smaller still where even that does not fit", () {
      // A block hanging off two edges is worse than a small one.
      var doc = CanvasDocument(
        size: const CanvasSize(ratio: CanvasRatio.wide, width: 2000),
        elements: [
          ShapeElement(const ElementBase(
              id: "s", x: 0, y: 0, width: 1900, height: 1000)),
        ],
      );
      var tall = doc
          .forShape(const CanvasSize(ratio: CanvasRatio.feedAd, width: 1000));

      expect(shapeIn(tall).width, lessThanOrEqualTo(1000));
      expect(shapeIn(tall).height, lessThanOrEqualTo(1250));
    });

    test("and never larger, however much room the new page has", () {
      var doc = CanvasDocument(
        size: const CanvasSize(ratio: CanvasRatio.wide, width: 500),
        elements: [
          ShapeElement(
              const ElementBase(id: "s", x: 10, y: 10, width: 100, height: 50)),
        ],
      );
      var big = doc
          .forShape(const CanvasSize(ratio: CanvasRatio.feedAd, width: 2000));
      expect(shapeIn(big).width, 100, reason: "type nobody chose is not type");
      expect(shapeIn(big).height, 50);
    });

    test("what covers the page goes on covering it", () {
      // A photograph behind everything is the page rather than something on
      // it: scaled with the design it would leave a band of nothing down the
      // side of the new shape.
      var doc = CanvasDocument(
        size: sizeOf(CanvasRatio.feedAd),
        elements: [
          ShapeElement(ElementBase(
              id: "back",
              width: sizeOf(CanvasRatio.feedAd).width.toDouble(),
              height: sizeOf(CanvasRatio.feedAd).height.toDouble())),
          ShapeElement(const ElementBase(
              id: "card", x: 100, y: 900, width: 800, height: 300)),
        ],
      );

      var wide = doc.forShape(sizeOf(CanvasRatio.wide));
      var back = wide.elementById("back")!;
      expect(back.width, sizeOf(CanvasRatio.wide).width);
      expect(back.height, sizeOf(CanvasRatio.wide).height);
      expect(back.x, 0);
      expect(back.y, 0);

      // And the card is not shrunk to the page's ratio because the backdrop
      // is large: the backdrop is left out of the design's own block.
      var card = wide.elementById("card")!;
      var by =
          sizeOf(CanvasRatio.wide).height / sizeOf(CanvasRatio.feedAd).height;
      expect(card.width, closeTo(800 * by, 1),
          reason: "carried at the share the page changed by");
      // It sat near the bottom of the tall page and sits near the bottom of
      // the wide one.
      expect((card.y + card.height / 2) / sizeOf(CanvasRatio.wide).height,
          closeTo(1050 / 1250, 0.02));
    });

    test("and gives it back untouched on the way home", () {
      var tall = documentAt(CanvasRatio.feedAd);
      var wide = tall.forShape(sizeOf(CanvasRatio.wide));

      // Worked on, at 16:9.
      wide = wide.withElement(
          shapeIn(wide).withBase(x: 7, y: 9, width: 111, height: 22));

      var back = wide.forShape(sizeOf(CanvasRatio.feedAd));
      expect(shapeIn(back).x, 100, reason: "the 4:5 is as it was left");
      expect(shapeIn(back).width, 400);

      var again = back.forShape(sizeOf(CanvasRatio.wide));
      expect(shapeIn(again).x, 7, reason: "and so is the 16:9");
      expect(shapeIn(again).width, 111);
    });

    test("a third shape is seeded from the one being left, not the first", () {
      var doc =
          documentAt(CanvasRatio.feedAd).forShape(sizeOf(CanvasRatio.wide));
      doc = doc.withElement(shapeIn(doc).withBase(x: 10, y: 10, width: 100));

      var square = doc.forShape(sizeOf(CanvasRatio.square));
      var by =
          canvasScale(sizeOf(CanvasRatio.wide), sizeOf(CanvasRatio.square));
      expect(shapeIn(square).width, closeTo(100 * by, 0.5));
      expect(
          shapeIn(square).base.layouts.keys, containsAll(["feedAd", "wide"]));
    });

    test("what an element *is* is one thing across every shape", () {
      // The whole bargain: layout per shape, everything else shared.
      var doc = CanvasDocument(
        size: sizeOf(CanvasRatio.feedAd),
        elements: [
          TextElement(const ElementBase(id: "t", width: 400, height: 100),
              text: "Spend or burn"),
        ],
      ).forShape(sizeOf(CanvasRatio.wide));

      var words = doc.elements.single as TextElement;
      doc = doc.withElement(words.copyWith(text: "Burn it"));
      var back = doc.forShape(sizeOf(CanvasRatio.feedAd));
      expect((back.elements.single as TextElement).text, "Burn it",
          reason: "fixed on one shape is fixed on all of them");
    });

    test("the master canvas is laid out with the rest", () {
      var doc = CanvasDocument(
        size: sizeOf(CanvasRatio.feedAd),
        scenes: [const CanvasScene(id: "a")],
        master: CanvasScene(id: "m", elements: [
          ShapeElement(const ElementBase(
              id: "logo", x: 40, y: 40, width: 200, height: 200)),
        ]),
        masterOn: true,
      );

      var wide = doc.forShape(sizeOf(CanvasRatio.wide));
      var logo = wide.master!.elements.single;
      expect(logo.base.layouts.keys, contains("feedAd"),
          reason: "put away like everything else");
      expect(logo.base.layouts["feedAd"]!.x, 40, reason: "as it was left");
    });

    test("a width change is not a shape change", () {
      // The width is the document's resolution rather than its shape, so
      // publishing wider must not re-lay-out anything.
      var doc = documentAt(CanvasRatio.wide);
      var bigger = doc.forShape(doc.size.copyWith(width: 2000));
      expect(shapeIn(bigger).width, 400);
      expect(shapeIn(bigger).base.layouts, isEmpty);
    });
  });

  group("the document's targets", () {
    test("are the shapes it has been designed at", () {
      var controller = CanvasController(documentAt(CanvasRatio.feedAd));
      addTearDown(controller.dispose);
      expect(controller.document.targets, isEmpty,
          reason: "one shape is not a responsive document");

      controller.setShape(sizeOf(CanvasRatio.wide));
      expect(controller.document.targets, ["feedAd", "wide"]);

      controller.setShape(sizeOf(CanvasRatio.square));
      expect(controller.document.targets, ["feedAd", "wide", "square"]);
    });

    test("and a new element is laid out for every one of them", () {
      var controller = CanvasController(documentAt(CanvasRatio.feedAd));
      addTearDown(controller.dispose);
      controller.setShape(sizeOf(CanvasRatio.wide));

      controller.addElement(ShapeElement(
          const ElementBase(id: "new", x: 0, y: 0, width: 200, height: 100)));

      var made = controller.document.elements.last;
      expect(made.base.layouts.keys, contains("feedAd"),
          reason: "added on the 16:9, it is on the 4:5 too");
      var by =
          canvasScale(sizeOf(CanvasRatio.wide), sizeOf(CanvasRatio.feedAd));
      expect(made.base.layouts["feedAd"]!.width, closeTo(200 * by, 0.5));
    });

    test("a shape can be given up, and its layouts go with it", () {
      var controller = CanvasController(documentAt(CanvasRatio.feedAd));
      addTearDown(controller.dispose);
      controller.setShape(sizeOf(CanvasRatio.wide));
      controller.setShape(sizeOf(CanvasRatio.square));

      controller.forgetShape("feedAd");
      expect(controller.document.targets, ["wide", "square"]);
      expect(shapeIn(controller.document).base.layouts.keys,
          isNot(contains("feedAd")));

      // The shape being looked at is not one that can be given up.
      controller.forgetShape("square");
      expect(controller.document.targets, ["wide", "square"]);
    });

    test("and a shape can be laid out again from another", () {
      // The same seeding a first visit gets -- the block measured, scaled by
      // how much the page changed, put where it sat. Anything else and the
      // way back from a mess would be a third arrangement nobody asked for.
      var controller = CanvasController(documentAt(CanvasRatio.feedAd));
      addTearDown(controller.dispose);
      controller.setShape(sizeOf(CanvasRatio.wide));
      var seeded = shapeIn(controller.document);

      // Dragged into a mess on the 16:9.
      controller.replaceElement(
          shapeIn(controller.document).withBase(x: 900, y: 900, width: 20));
      controller.resetShape("feedAd");

      var back = shapeIn(controller.document);
      expect(back.x, closeTo(seeded.x, 0.5));
      expect(back.y, closeTo(seeded.y, 0.5));
      expect(back.width, closeTo(seeded.width, 0.5));
      expect(back.height, closeTo(seeded.height, 0.5));
      expect(back.base.typeScale, closeTo(seeded.base.typeScale, 0.01));
    });
  });

  test("a custom shape is one shape, whatever it is set to", () {
    // Keyed by the numbers, typing a new aspect would leave the document
    // pointing at a shape nothing is laid out for.
    var custom = const CanvasSize(
        ratio: CanvasRatio.custom, width: 1000, customRatio: 1.5);
    expect(shapeKey(custom), shapeKey(custom.copyWith(customRatio: 0.8)));
    expect(shapeKey(sizeOf(CanvasRatio.wide)),
        shapeKey(sizeOf(CanvasRatio.wide).copyWith(width: 4000)),
        reason: "and the width is the resolution, not the shape");
  });

  group("the design inside the box", () {
    TextElement wordsIn(CanvasDocument d) => d.elements.single as TextElement;

    CanvasDocument headline(CanvasRatio ratio) => CanvasDocument(
          size: sizeOf(ratio),
          elements: [
            TextElement(
              const ElementBase(id: "t", x: 0, y: 0, width: 800, height: 200),
              text: "Spend or burn",
              textSpec: const TextSpec(fontSize: 60),
            ),
          ],
        );

    test("comes down with the box", () {
      // Scaled without this a headline keeps the size it had on the page
      // before and runs out of its frame.
      var doc = headline(CanvasRatio.feedAd);
      var wide = doc.forShape(sizeOf(CanvasRatio.wide));
      var by =
          sizeOf(CanvasRatio.wide).height / sizeOf(CanvasRatio.feedAd).height;

      expect(wordsIn(wide).textSpec.fontSize, closeTo(60 * by, 0.5));
      expect(wordsIn(wide).base.typeScale, closeTo(by, 0.01));
    });

    test("and is left alone where the page kept its shape", () {
      var doc = headline(CanvasRatio.feedAd);
      var same = doc
          .forShape(const CanvasSize(ratio: CanvasRatio.feedAd, width: 2000));
      expect(wordsIn(same).textSpec.fontSize, 60,
          reason: "a width is a resolution, not a shape");
    });

    test("and each shape keeps its own", () {
      var doc = headline(CanvasRatio.feedAd).forShape(sizeOf(CanvasRatio.wide));
      // Pulled down a notch on the wide one, the way the panel does it.
      var here = wordsIn(doc);
      doc = doc.withElement(here
          .scaledBy(0.5 / here.base.typeScale)
          .withBase(typeScale: 0.5) as TextElement);

      var back = doc.forShape(sizeOf(CanvasRatio.feedAd));
      expect(wordsIn(back).textSpec.fontSize, closeTo(60, 0.5),
          reason: "the 4:5 is as it was");
      expect(wordsIn(back).base.typeScale, 1);

      var again = back.forShape(sizeOf(CanvasRatio.wide));
      expect(again.elements.single.base.typeScale, 0.5);
      expect(wordsIn(again).textSpec.fontSize, closeTo(30, 0.5),
          reason: "and the 16:9 is as it was left");
    });
  });

  group("a shape, a line and a path on another page shape", () {
    // A page shape a little over half the height: everything inside the
    // box comes down with it, as a text's type does, or an outline that
    // fits its shape on one page is twice as heavy on the other.
    var by =
        sizeOf(CanvasRatio.wide).height / sizeOf(CanvasRatio.feedAd).height;
    CanvasElement onWide(CanvasElement e) =>
        CanvasDocument(size: sizeOf(CanvasRatio.feedAd), elements: [e])
            .forShape(sizeOf(CanvasRatio.wide))
            .elements
            .single;

    test("a shape's words, outline, corners and padding come down", () {
      var s = onWide(const ShapeElement(
        ElementBase(id: "s", x: 100, y: 50, width: 400, height: 200),
        text: "Spend",
        textSpec: TextSpec(fontSize: 40),
        strokeWidth: 6,
        cornerRadius: 20,
        radTL: 10,
        padding: 12,
        padL: 4,
      )) as ShapeElement;
      expect(s.textSpec.fontSize, closeTo(40 * by, 0.01));
      expect(s.strokeWidth, closeTo(6 * by, 0.01));
      expect(s.cornerRadius, closeTo(20 * by, 0.01));
      expect(s.radTL, closeTo(10 * by, 0.01));
      expect(s.radTR, isNull, reason: "a corner of its own stays unset");
      expect(s.padding, closeTo(12 * by, 0.01));
      expect(s.padL, closeTo(4 * by, 0.01));
    });

    test("and what is a share of its box stays as it is", () {
      var s = onWide(const ShapeElement(
              ElementBase(id: "s", x: 100, y: 50, width: 400, height: 200),
              shape: ShapeKind.speechBubble,
              bubble: SpeechBubbleSpec(tailLength: 0.8, tailWidth: 0.5)))
          as ShapeElement;
      expect((s.bubble.tailLength, s.bubble.tailWidth), (0.8, 0.5));
    });

    for (var e in <StrokedElement>[
      const LineElement(
          ElementBase(id: "l", x: 100, y: 50, width: 400, height: 200),
          strokeWidth: 8,
          dash: 20,
          endSize: 2),
      PathElement(
          const ElementBase(id: "p", x: 100, y: 50, width: 400, height: 200),
          nodes: PathElement.defaultNodes(),
          strokeWidth: 8,
          dash: 20,
          endSize: 2),
    ]) {
      test(
          "a ${e.kind.label.toLowerCase()}'s width and dash come down, its "
          "ends with its width", () {
        var s = (onWide(e) as StrokedElement).stroke;
        expect(s.strokeWidth, closeTo(8 * by, 0.01));
        expect(s.dash, closeTo(20 * by, 0.01));
        expect(s.endSize, 2, reason: "a multiple of the width");
      });
    }

    test("and each goes back as it was on the shape it was made on", () {
      var doc = CanvasDocument(size: sizeOf(CanvasRatio.feedAd), elements: [
        const ShapeElement(
            ElementBase(id: "s", x: 100, y: 50, width: 400, height: 200),
            strokeWidth: 6),
        const LineElement(
            ElementBase(id: "l", x: 100, y: 50, width: 400, height: 200),
            strokeWidth: 8),
      ]);
      var back = doc
          .forShape(sizeOf(CanvasRatio.wide))
          .forShape(sizeOf(CanvasRatio.feedAd));
      expect((back.elementById("s") as ShapeElement).strokeWidth,
          closeTo(6, 1e-9));
      expect(
          (back.elementById("l") as LineElement).strokeWidth, closeTo(8, 1e-9));
    });
  });

  group("words", () {
    TextElement wordsIn(CanvasDocument d) => d.elements.single as TextElement;

    CanvasDocument headline(String text) => CanvasDocument(
          size: sizeOf(CanvasRatio.feedAd),
          elements: [
            TextElement(
              const ElementBase(id: "t", width: 800, height: 200),
              text: text,
            ),
          ],
        );

    test("are shared until a shape is given its own", () {
      var doc =
          headline("The long headline").forShape(sizeOf(CanvasRatio.wide));
      expect(wordsIn(doc).text, "The long headline");

      // Typed on the 16:9, where this element has no words of its own: every
      // other shape is saying the same thing, so they all take it.
      doc = doc.withElement(wordsIn(doc).copyWith(text: "A better headline"));
      var back = doc.forShape(sizeOf(CanvasRatio.feedAd));
      expect(wordsIn(back).text, "A better headline");
    });

    test("and a shape with its own keeps them, and leaves the rest alone", () {
      var doc =
          headline("The long headline").forShape(sizeOf(CanvasRatio.wide));

      // Own words on the 16:9.
      doc = doc.withElement(wordsIn(doc)
          .withBase(ownText: true)
          .let((e) => (e as TextElement).copyWith(text: "Short")));

      var tall = doc.forShape(sizeOf(CanvasRatio.feedAd));
      expect(wordsIn(tall).text, "The long headline",
          reason: "the shapes that share go on sharing");
      expect(wordsIn(tall).base.ownText, isFalse);

      var wide = tall.forShape(sizeOf(CanvasRatio.wide));
      expect(wordsIn(wide).text, "Short", reason: "and this one keeps its own");
      expect(wordsIn(wide).base.ownText, isTrue);

      // Editing the shared words does not touch the one with its own.
      var edited = wide
          .forShape(sizeOf(CanvasRatio.feedAd))
          .let((d) => d.withElement(wordsIn(d).copyWith(text: "Longer still")))
          .forShape(sizeOf(CanvasRatio.wide));
      expect(wordsIn(edited).text, "Short");
      expect(wordsIn(edited.forShape(sizeOf(CanvasRatio.feedAd))).text,
          "Longer still");
    });

    test("a new shape follows the shared words, not one shape's own", () {
      var doc =
          headline("The long headline").forShape(sizeOf(CanvasRatio.wide));
      doc = doc.withElement(wordsIn(doc)
          .withBase(ownText: true)
          .let((e) => (e as TextElement).copyWith(text: "Short")));

      var square = doc.forShape(sizeOf(CanvasRatio.square));
      expect(wordsIn(square).text, "The long headline");
      expect(wordsIn(square).base.ownText, isFalse);
    });
  });

  test("a shape's short name tells the files apart", () {
    // What names one file per shape when a canvas is published at all of
    // them: "card-16x9.png" beside "card-4x5.png".
    expect(shapeTag("wide"), "16x9");
    expect(shapeTag("feedAd"), "4x5", reason: "the words after it are dropped");
    expect(shapeTag("square"), "1x1");
    expect(shapeTag("a4"), "A4");
  });

  group("resizing on one shape", () {
    TextElement wordsOf(CanvasDocument d) => d.elements.single as TextElement;

    CanvasDocument card(CanvasRatio ratio) => CanvasDocument(
          size: sizeOf(ratio),
          elements: [
            TextElement(
              const ElementBase(
                  id: "t", x: 100, y: 100, width: 400, height: 200),
              text: "Spend or burn",
              textSpec: const TextSpec(fontSize: 60),
            ),
          ],
        );

    test("does not reach the other shapes", () {
      // Scaling the design on one shape used to leave typeScale describing
      // the design as it was before, so going to another shape undid the
      // scaling by the wrong amount -- elements resized together came back
      // at different sizes. Reported with screenshots of a table and a badge
      // at two different scales.
      var doc = card(CanvasRatio.feedAd).forShape(sizeOf(CanvasRatio.wide));
      var onWide = wordsOf(doc);
      var seeded = onWide.textSpec.fontSize;

      // Scaled up on the 16:9, the way the stage does it: the design and the
      // number that says how much it has been scaled by, together.
      doc = doc.withElement(onWide
          .scaledBy(2)
          .withBase(typeScale: onWide.base.typeScale * 2) as TextElement);
      expect(wordsOf(doc).textSpec.fontSize, closeTo(seeded * 2, 0.5));

      // The 4:5 is exactly as it was left.
      var back = doc.forShape(sizeOf(CanvasRatio.feedAd));
      expect(wordsOf(back).textSpec.fontSize, closeTo(60, 0.5));
      expect(wordsOf(back).width, 400);

      // And the 16:9 still has what was done to it.
      var again = back.forShape(sizeOf(CanvasRatio.wide));
      expect(wordsOf(again).textSpec.fontSize, closeTo(seeded * 2, 0.5));
    });

    test("and two elements scaled together stay in step", () {
      var doc = CanvasDocument(
        size: sizeOf(CanvasRatio.feedAd),
        elements: [
          TextElement(
            const ElementBase(id: "a", width: 400, height: 200),
            text: "One",
            textSpec: const TextSpec(fontSize: 60),
          ),
          TextElement(
            const ElementBase(id: "b", x: 500, width: 200, height: 100),
            text: "Two",
            textSpec: const TextSpec(fontSize: 30),
          ),
        ],
      ).forShape(sizeOf(CanvasRatio.wide));

      // Both scaled by the same amount on the wide shape.
      for (var id in ["a", "b"]) {
        var e = doc.elementById(id)! as TextElement;
        doc = doc.withElement(e
            .scaledBy(1.5)
            .withBase(typeScale: e.base.typeScale * 1.5) as TextElement);
      }
      var sizes = [
        for (var e in doc.elements) (e as TextElement).textSpec.fontSize,
      ];

      var back = doc
          .forShape(sizeOf(CanvasRatio.feedAd))
          .forShape(sizeOf(CanvasRatio.wide));
      expect([
        for (var e in back.elements) (e as TextElement).textSpec.fontSize,
      ], [
        closeTo(sizes[0], 0.5),
        closeTo(sizes[1], 0.5),
      ]);
    });
  });

  group("an element given its own design on a shape", () {
    TextElement wordsOf(CanvasDocument d, String id) =>
        d.elementById(id)! as TextElement;

    CanvasDocument two() => CanvasDocument(
          size: sizeOf(CanvasRatio.feedAd),
          elements: [
            TextElement(
              const ElementBase(id: "t", width: 400, height: 200),
              text: "Spend or burn",
              textSpec: const TextSpec(fontSize: 60, weight: 400),
            ),
          ],
        ).forShape(sizeOf(CanvasRatio.wide));

    test("keeps what is done to it, and takes nothing from elsewhere", () {
      var doc = two();
      // Detached on the 16:9 and made bold there.
      doc = doc.withElement(detachedHere(wordsOf(doc, "t")));
      doc = doc.withElement(wordsOf(doc, "t").copyWith(
          textSpec: wordsOf(doc, "t").textSpec.copyWith(weight: 900)));

      // The 4:5 is untouched by that.
      var tall = doc.forShape(sizeOf(CanvasRatio.feedAd));
      expect(wordsOf(tall, "t").textSpec.weight, 400);
      expect(wordsOf(tall, "t").base.ownDesign, isFalse);

      // Changed on the shared shape...
      tall = tall.withElement(wordsOf(tall, "t").copyWith(
          textSpec: wordsOf(tall, "t").textSpec.copyWith(weight: 100)));

      // ...and the detached shape still has its own.
      var wide = tall.forShape(sizeOf(CanvasRatio.wide));
      expect(wordsOf(wide, "t").textSpec.weight, 900);
      expect(wordsOf(wide, "t").base.ownDesign, isTrue);
    });

    test("and goes back to the shared design when it is switched off", () {
      var doc = two();
      doc = doc.withElement(detachedHere(wordsOf(doc, "t")));
      doc = doc.withElement(wordsOf(doc, "t").copyWith(
          textSpec: wordsOf(doc, "t").textSpec.copyWith(weight: 900)));
      doc = doc
          .forShape(sizeOf(CanvasRatio.feedAd))
          .forShape(sizeOf(CanvasRatio.wide));
      expect(wordsOf(doc, "t").textSpec.weight, 900);

      // Switched off, and away and back: the shared design again.
      doc = doc.withElement(sharedAgain(wordsOf(doc, "t")));
      doc = doc
          .forShape(sizeOf(CanvasRatio.feedAd))
          .forShape(sizeOf(CanvasRatio.wide));
      expect(wordsOf(doc, "t").textSpec.weight, 400);
    });
  });

  // the owner, 2026-12-11: text resized on the 1:1 resized it on the 16:9 too.
  // On every shape but the canvas's first an element has its own design,
  // taken the first time it is shown there.
  group("on a shape other than the first", () {
    TextElement wordsOf(CanvasDocument d, String id) =>
        d.elementById(id)! as TextElement;

    CanvasDocument first() => CanvasDocument(
          size: sizeOf(CanvasRatio.wide),
          targets: const ["wide"],
          elements: [
            TextElement(
              const ElementBase(id: "t", width: 400, height: 200),
              text: "Spend or burn",
              textSpec: const TextSpec(fontSize: 60, weight: 400),
            ),
          ],
        );

    CanvasDocument bigger(CanvasDocument d) => d.withElement(wordsOf(d, "t")
        .copyWith(textSpec: wordsOf(d, "t").textSpec.copyWith(fontSize: 90)));

    test("an element is its own, so what is done there stays there", () {
      var square = first().forShape(sizeOf(CanvasRatio.square));
      expect(wordsOf(square, "t").base.ownDesign, isTrue);
      square = bigger(square).withElement(
          wordsOf(bigger(square), "t").withBase(width: 300, height: 120));

      var wide = square.forShape(sizeOf(CanvasRatio.wide));
      expect(wordsOf(wide, "t").textSpec.fontSize, 60,
          reason: "the 16:9's type is as it was");
      expect(wordsOf(wide, "t").base.width, 400);
      expect(wordsOf(wide, "t").base.ownDesign, isFalse);

      square = wide.forShape(sizeOf(CanvasRatio.square));
      expect(wordsOf(square, "t").textSpec.fontSize, 90);
      expect(wordsOf(square, "t").base.width, 300);
    });

    test("and the first shape's changes don't reach it after", () {
      var wide = first()
          .forShape(sizeOf(CanvasRatio.square))
          .forShape(sizeOf(CanvasRatio.wide));
      var square = bigger(wide).forShape(sizeOf(CanvasRatio.square));
      expect(wordsOf(square, "t").textSpec.fontSize, 60);
    });

    test("but it starts from the design as it is when first shown", () {
      var square = bigger(first()).forShape(sizeOf(CanvasRatio.square));
      expect(wordsOf(square, "t").textSpec.fontSize, 90);
    });

    test("words are still one set", () {
      var square = first().forShape(sizeOf(CanvasRatio.square));
      square =
          square.withElement(wordsOf(square, "t").copyWith(text: "Burn it"));
      var wide = square.forShape(sizeOf(CanvasRatio.wide));
      expect(wordsOf(wide, "t").text, "Burn it");
    });

    test("shared again, it stays shared on the next visit", () {
      var square = first().forShape(sizeOf(CanvasRatio.square));
      square = square.withElement(sharedAgain(wordsOf(square, "t")));
      square = square
          .forShape(sizeOf(CanvasRatio.wide))
          .forShape(sizeOf(CanvasRatio.square));
      expect(wordsOf(square, "t").base.ownDesign, isFalse);
    });

    test("an element added there is its own at once", () {
      var square = first().forShape(sizeOf(CanvasRatio.square));
      square = square.addElement(TextElement(
          const ElementBase(id: "n", width: 200, height: 80),
          text: "New",
          textSpec: const TextSpec(fontSize: 30)));
      expect(wordsOf(square, "n").base.ownDesign, isTrue);
    });

    test("and one added on the first shape, when it is first shown there", () {
      var wide = first()
          .forShape(sizeOf(CanvasRatio.square))
          .forShape(sizeOf(CanvasRatio.wide));
      wide = wide.addElement(TextElement(
          const ElementBase(id: "n", width: 200, height: 80),
          text: "New",
          textSpec: const TextSpec(fontSize: 30)));
      expect(wordsOf(wide, "n").base.ownDesign, isFalse);
      var square = wide.forShape(sizeOf(CanvasRatio.square));
      expect(wordsOf(square, "n").base.ownDesign, isTrue);
    });

    test("and the first shape itself stays shared", () {
      var wide = first()
          .forShape(sizeOf(CanvasRatio.square))
          .forShape(sizeOf(CanvasRatio.wide));
      expect(wordsOf(wide, "t").base.ownDesign, isFalse);
    });

    test("what has not been shown yet says so through a save", () {
      var square = first().forShape(sizeOf(CanvasRatio.square));
      var back = CanvasDocument.fromJson(jsonDecode(
          jsonEncode(square.forShape(sizeOf(CanvasRatio.wide)).toJson())));
      expect(back.elements.single.base.layouts["square"]!.fresh, isFalse,
          reason: "the 1:1 has been shown");
      // Both shapes are targets once the app has switched (setShape).
      var added = back.copyWith(targets: const ["wide", "square"]).addElement(
          TextElement(const ElementBase(id: "n", width: 200, height: 80),
              text: "New"));
      var again =
          CanvasDocument.fromJson(jsonDecode(jsonEncode(added.toJson())));
      expect(again.elementById("n")!.base.layouts["square"]!.fresh, isTrue);
    });
  });

  group("a picture's framing and crop", () {
    ImageElement pictureOf(CanvasDocument d) =>
        d.elements.single as ImageElement;

    CanvasDocument withPicture() => CanvasDocument(
          size: sizeOf(CanvasRatio.feedAd),
          elements: [
            const ImageElement(
              ElementBase(id: "p", width: 400, height: 500),
              assetId: "a",
            ),
          ],
        ).forShape(sizeOf(CanvasRatio.wide));

    test("belong to the shape, without anything being detached", () {
      // Which part of a photograph is showing is a decision about a frame,
      // and the frame is a different shape on every one of these.
      var doc = withPicture();
      doc = doc.withElement(pictureOf(doc).copyWith(
        framing: const ImageFraming(x: 0, zoom: 2),
        crop: const ImageCrop(left: 0.25),
      ));

      var tall = doc.forShape(sizeOf(CanvasRatio.feedAd));
      expect(pictureOf(tall).framing.zoom, 1, reason: "the 4:5 is as it was");
      expect(pictureOf(tall).crop.left, 0);
      expect(pictureOf(tall).base.ownDesign, isFalse,
          reason: "and nothing had to be detached for it");

      var wide = tall.forShape(sizeOf(CanvasRatio.wide));
      expect(pictureOf(wide).framing.zoom, 2);
      expect(pictureOf(wide).framing.x, 0);
      expect(pictureOf(wide).crop.left, 0.25);
    });

    test("and the picture itself is still one picture", () {
      // Changed on the shape the canvas was made at, before the 16:9 has
      // been shown: the 16:9 starts from it.
      var doc = CanvasDocument(
        size: sizeOf(CanvasRatio.feedAd),
        elements: [
          const ImageElement(ElementBase(id: "p", width: 400, height: 500),
              assetId: "a", fit: ImageFit.contain),
        ],
      );
      var wide = doc.forShape(sizeOf(CanvasRatio.wide));
      expect(pictureOf(wide).fit, ImageFit.contain,
          reason: "how it fits is part of the shared design");
      expect(pictureOf(wide).assetId, "a");
    });
  });

  group("the file", () {
    test("carries the layouts and the targets through a save", () {
      var controller = CanvasController(documentAt(CanvasRatio.feedAd));
      addTearDown(controller.dispose);
      controller.setShape(sizeOf(CanvasRatio.wide));

      var back = CanvasDocument.decode(controller.document.encode())!;
      expect(back.targets, ["feedAd", "wide"]);
      var layouts = (back.elements.single).base.layouts;
      expect(layouts.keys, ["feedAd"]);
      expect(layouts["feedAd"]!.x, 100);
      expect(layouts["feedAd"]!.width, 400);
    });

    test("and a document saved before any of this reads as one shape", () {
      var old = CanvasDocument.decode(
          '{"elements":[{"kind":"shape","id":"s","x":1,"y":2,"w":3,"h":4}]}')!;
      expect(old.targets, isEmpty);
      expect(old.elements.single.base.layouts, isEmpty);
    });
  });
}
