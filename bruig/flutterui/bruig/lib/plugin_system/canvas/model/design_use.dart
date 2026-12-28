// design_use.dart is what a chart's or a table's design suits, by which the
// two galleries are filtered.

/// DesignUse is what a design suits: infographic, explainer video, analysis.
enum DesignUse {
  infographic("Infographic"),
  video("Video"),
  analysis("Analysis");

  final String label;
  const DesignUse(this.label);
}
