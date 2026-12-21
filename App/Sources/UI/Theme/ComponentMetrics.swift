import Foundation

/// Component dimensions from the CVI component docs and previews that tokens.json has no token for
/// (page-dot pill, switch, chip height, chart heights). Kept here, next to the generated tokens, so
/// views and components hold no size literals. Values that do have a token are derived from it.
enum ComponentMetrics {
    // StatusLine
    /// Connection dot on status lines.
    static let statusDot: CGFloat = 8
    /// Glyph size inside a 44 pt round icon button (gear, close, pulse).
    static let iconGlyph: CGFloat = 20
    /// Battery glyph beside the percent on the status line.
    static let statusGlyph: CGFloat = 13

    // PageDots
    /// Current page: an accent pill this wide.
    static let pageDotActiveWidth: CGFloat = 22
    /// Other pages: a dot this size (also the pill height).
    static let pageDot: CGFloat = 6
    /// Each dot with its label is one target at least this wide.
    static let pageDotTargetWidth: CGFloat = 72

    // Toggle (51 × 31 switch, 27 pt knob, 2 pt inset)
    static let toggleWidth: CGFloat = 51
    static let toggleHeight: CGFloat = 31
    static let toggleInset: CGFloat = 2
    static var toggleKnob: CGFloat { toggleHeight - 2 * toggleInset }

    // SegmentedControl
    /// Segment height; the track adds `ThemeSpace.s1` padding around it.
    static let segmentHeight: CGFloat = 40

    // Button
    /// Primary and secondary button height.
    static let buttonHeight: CGFloat = 50
    /// Hairline around secondary buttons and unselected day chips, and between list rows.
    static let hairline: CGFloat = 1

    // ResultChip
    static let chipHeight: CGFloat = 28
    /// Horizontal padding inside a chip.
    static let chipPadding: CGFloat = 10
    /// Glyph inside a chip.
    static let chipGlyph: CGFloat = 12

    // TrackerRing
    /// The ring is drawn inside the 300 pt frame at radius 128 (the CVI preview's geometry).
    static var ringInset: CGFloat { ThemeSize.ringSize / 2 - 128 - ThemeSize.ringStroke / 2 }
    /// Width of the heart rate stack inside the ring.
    static let ringContentWidth: CGFloat = 220

    // Strap test check rows
    /// A check row (title over a status line, chip, run button) is taller than a plain row.
    static let checkRowHeight: CGFloat = 64

    // Charts
    static let liveChartHeight: CGFloat = 180
    static let motionChartHeight: CGFloat = 48
    static let weekChartHeight: CGFloat = 110
    static let sparklineHeight: CGFloat = 32
    /// Line width of the heart rate and sparkline strokes.
    static let chartLine: CGFloat = 2
    /// The newest point's dot on a sparkline (Charts symbol area).
    static let sparklineDotArea: CGFloat = 40
    /// Width ratio of a bar in the 7-night chart.
    static let weekBarRatio: CGFloat = 0.82
    /// Corner radius of a bar in the 7-night chart.
    static var weekBarRadius: CGFloat { ThemeSpace.s1 }
    /// Disabled controls are drawn at this opacity.
    static let disabledOpacity: Double = 0.5
}

extension ComponentMetrics {
    /// Opacity of a button while pressed.
    static let pressedOpacity: Double = 0.75
    /// Tile values may shrink to this scale to fit one line.
    static let valueMinScale: CGFloat = 0.7
    /// Display numbers may shrink to this scale to fit.
    static let displayMinScale: CGFloat = 0.5
    /// Night card metrics may shrink to this scale.
    static let metricMinScale: CGFloat = 0.6
    static let ringAnimationSeconds: Double = 0.4
    static let toggleAnimationSeconds: Double = 0.2
    static let pageAnimationSeconds: Double = 0.25
}

extension ComponentMetrics {
    /// The wake-time wheel sheet.
    static let timeSheetHeight: CGFloat = 300
    /// Chart width used before the Live graph card has been measured.
    static var defaultChartWidth: CGFloat { ThemeSize.screenWidth - 2 * ThemeSpace.s5 - 2 * ThemeSpace.s4 }
}

extension ComponentMetrics {
    // Alarm hero transitions
    static let heroBlurRadius: CGFloat = 24
    /// Flip turns about the horizontal axis, like a departure board.
    static let heroFlipAxis: (x: CGFloat, y: CGFloat, z: CGFloat) = (1, 0, 0)
    static let heroFlipDegrees: Double = 90
    static let heroZoomScale: CGFloat = 0.6

    // Alarm toast
    static let toastShadowRadius: CGFloat = 12

    // Alarm confirm sheet (mockup: 56 pt buttons, title row, 8 pt gaps)
    static let confirmButtonHeight: CGFloat = 56
    /// First-frame height before the sheet measures itself: title row + action + gap + Cancel + bottom gap.
    static let confirmSheetHeight: CGFloat = 180

    // Ringing screen (the CVI board's 96 pt strap disc inside a 160 pt pulse area)
    static let ringingDisc: CGFloat = 96
    static let ringingPulseArea: CGFloat = 160
    static let ringingDiscGlyph: CGFloat = 40
    static let ringingPulseSeconds: Double = 2.4
    static let ringingPulseStartScale: CGFloat = 0.6
    static let ringingPulseEndScale: CGFloat = 1.5
    static let ringingPulseStartOpacity: Double = 0.55
    static let ringingPulseLine: CGFloat = 2
    /// With Reduce Motion the pulse is one static ring.
    static let ringingStaticScale: CGFloat = 1.1
    static let ringingStaticOpacity: Double = 0.25
    static let ringingStopHeight: CGFloat = 56
    /// A closing sheet needs about this long before a full-screen cover can present.
    static let sheetDismissSeconds: Double = 0.6

    // Strap test (variant B boards)
    /// Hub and "pushed page" rows with a title and a summary line.
    static let navRowHeight: CGFloat = 68
    /// Side padding inside the small row buttons (Set, Start, Read, ×1…).
    static let pillButtonPadding: CGFloat = 14
    /// Connection dot on the Strap test status card (larger than the status-line dot).
    static let statusCardDot: CGFloat = 10
    /// Floating Mark pill height and the held-open panel width.
    static let floatingPillHeight: CGFloat = 52
    static let floatingPanelWidth: CGFloat = 280
    /// How many newest log lines the floating panel shows.
    static let floatingPanelLogLines = 3
    /// Hold time that opens the floating panel instead of marking.
    static let floatingHoldSeconds: Double = 0.4
    /// Lines the note field grows to before it scrolls.
    static let noteFieldLines = 3
}
