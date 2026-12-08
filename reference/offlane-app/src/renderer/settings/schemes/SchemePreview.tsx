import { useId } from 'react';

import {
  MATERIAL,
  type SchemeColours,
  type SchemeMode,
} from 'offlane-core/shared/launcher/scheme';

/**
 * A small picture of the launcher drawn by one set of a scheme's colours:
 * the search field, a few rows with one selected, a calculation, the footer
 * and the actions menu. Each colour goes in as an SVG fill, so the picture
 * follows a set as it is edited. The glass behind the panel is stood in for
 * by a flat grey, as the contrast check does.
 */
export function SchemePreview({
  colours,
  mode,
  label,
  className,
}: {
  colours: SchemeColours;
  mode: SchemeMode;
  /** What the picture is of, read out in its place. */
  label: string;
  className?: string;
}) {
  const clip = useId();
  return (
    <svg
      role="img"
      aria-label={label}
      viewBox="0 0 300 190"
      className={className}
      fontFamily="inherit"
    >
      <clipPath id={clip}>
        <rect width="300" height="190" rx="14" />
      </clipPath>
      <g clipPath={`url(#${clip})`}>
        <rect width="300" height="190" fill={MATERIAL[mode]} />
        <rect width="300" height="190" fill={colours.tint} />
        {/* The search field. */}
        <circle
          cx="18"
          cy="17"
          r="4.5"
          fill="none"
          stroke={colours.faint}
          strokeWidth="1.5"
        />
        <text x="32" y="21" fontSize="9" fill={colours.faint}>
          Search for Apps and Commands…
        </text>
        <rect y="33" width="300" height="0.5" fill={colours.line} />
        {/* Rows, the first of them selected. */}
        <text x="14" y="48" fontSize="6" fill={colours.soft}>
          Suggestions
        </text>
        <rect
          x="6"
          y="54"
          width="288"
          height="20"
          rx="6"
          fill={colours.active}
        />
        <rect
          x="13"
          y="58"
          width="12"
          height="12"
          rx="3.5"
          fill={colours['icon-tile']}
        />
        <text x="32" y="67" fontSize="7.5" fill={colours.ink}>
          Compress Video
        </text>
        <text x="96" y="67" fontSize="7" fill={colours.soft}>
          Offlane
        </text>
        <text
          x="287"
          y="67"
          fontSize="6.5"
          textAnchor="end"
          fill={colours.soft}
        >
          Command
        </text>
        <rect
          x="13"
          y="80"
          width="12"
          height="12"
          rx="3.5"
          fill={colours.line}
        />
        <text x="32" y="89" fontSize="7.5" fill={colours.ink}>
          Saved Text
        </text>
        <text x="76" y="89" fontSize="7" fill={colours.insert}>
          {'{clipboard}'}
        </text>
        <text
          x="287"
          y="89"
          fontSize="6.5"
          textAnchor="end"
          fill={colours.done}
        >
          Done
        </text>
        {/* A calculation. */}
        <text x="14" y="112" fontSize="9" fill={colours.ink}>
          12
        </text>
        <text x="27" y="112" fontSize="9" fill={colours['calc-unit']}>
          km
        </text>
        <text x="43" y="112" fontSize="9" fill={colours['calc-operator']}>
          +
        </text>
        <text x="52" y="112" fontSize="9" fill={colours.ink}>
          3
        </text>
        <text x="59" y="112" fontSize="9" fill={colours['calc-unit']}>
          mi
        </text>
        <text x="14" y="126" fontSize="6.5" fill={colours.error}>
          Couldn’t Finish
        </text>
        <text x="62" y="126" fontSize="6.5" fill={colours['error-soft']}>
          The file is missing.
        </text>
        {/* A form's field, with the keys. */}
        <rect
          x="13"
          y="134"
          width="120"
          height="16"
          rx="5"
          fill={colours.field}
          stroke={colours['focus-edge']}
          strokeWidth="0.75"
        />
        <rect
          x="11.5"
          y="132.5"
          width="123"
          height="19"
          rx="6.5"
          fill="none"
          stroke={colours.focus}
          strokeWidth="1.5"
        />
        <text x="19" y="145" fontSize="7" fill={colours.ink}>
          Name
        </text>
        {/* The footer's bar. */}
        <rect y="162" width="300" height="0.5" fill={colours.line} />
        <rect y="162.5" width="300" height="27.5" fill={colours.bar} />
        <text x="14" y="179" fontSize="6.5" fill={colours.soft}>
          Open
        </text>
        <rect
          x="34"
          y="171"
          width="11"
          height="11"
          rx="3"
          fill="none"
          stroke={colours.line}
          strokeWidth="0.75"
        />
        <text
          x="39.5"
          y="179"
          fontSize="6.5"
          textAnchor="middle"
          fill={colours.soft}
        >
          ↵
        </text>
        {/* The actions menu, over the rows. */}
        <rect
          x="176"
          y="98"
          width="116"
          height="56"
          rx="7"
          fill={colours.menu}
          stroke={colours.line}
          strokeWidth="0.5"
        />
        <rect
          x="180"
          y="102"
          width="108"
          height="15"
          rx="4.5"
          fill={colours.active}
        />
        <text x="186" y="112.5" fontSize="7" fill={colours.ink}>
          Open
        </text>
        <text x="186" y="128.5" fontSize="7" fill={colours.soft}>
          Copy Name
        </text>
        <text x="186" y="144.5" fontSize="7" fill={colours.danger}>
          Remove
        </text>
      </g>
    </svg>
  );
}
