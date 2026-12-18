#!/bin/bash
# Views read roles only: no colour or size literals in App/Sources/UI outside UI/Theme.
cd "$(git rev-parse --show-toplevel)"
files=$(find App/Sources/UI -name '*.swift' -not -path '*/Theme/*')
grep -nE '0x[0-9A-Fa-f]{6}|#[0-9A-Fa-f]{6}|Color\((red|white|hue|\.sRGB|rgb|hex)|Color\.(white|black|gray|red|green|blue|yellow|orange|primary|secondary)|UIColor|\.(system|custom)\([^)]*size: *[0-9]|[^A-Za-z](width|height|spacing|padding|minLength|lineWidth|cornerRadius|minHeight|minWidth|maxHeight|tracking|offset|x|y): *-?[0-9]+(\.[0-9]+)?[,)]|\.(padding|tracking|opacity|cornerRadius|symbolSize|minimumScaleFactor)\(-?[0-9]|\.(foregroundStyle|foregroundColor|tint|background)\(\.(red|blue|green|gray|white|black|orange|yellow|secondary|primary)' $files | grep -vE 'spacing: 0[,)]|minLength: 0\)|\.opacity\((1|0)\)' && exit 1
echo "UI literals: none"

