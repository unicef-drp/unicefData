{smcl}
{* *! version 3.0.1  09Dec2026}{...}
{vieweralsosee "yaml" "help yaml"}{...}
{vieweralsosee "yaml examples" "help yaml_examples"}{...}
{viewerjumpto "v3.0.1" "yaml_whatsnew##v301"}{...}
{viewerjumpto "v3.0.0" "yaml_whatsnew##v300"}{...}
{viewerjumpto "v2.1.0" "yaml_whatsnew##v210"}{...}
{viewerjumpto "v2.0.1" "yaml_whatsnew##v201"}{...}
{viewerjumpto "v2.0.0" "yaml_whatsnew##v200"}{...}
{viewerjumpto "v1.9.2" "yaml_whatsnew##v192"}{...}
{viewerjumpto "v1.9.0" "yaml_whatsnew##v190"}{...}
{viewerjumpto "v1.8.0" "yaml_whatsnew##v180"}{...}
{viewerjumpto "v1.7.0" "yaml_whatsnew##v170"}{...}
{viewerjumpto "v1.6.0" "yaml_whatsnew##v160"}{...}
{viewerjumpto "v1.5.1" "yaml_whatsnew##v151"}{...}
{viewerjumpto "v1.5.0" "yaml_whatsnew##v150"}{...}
{viewerjumpto "v1.4.0" "yaml_whatsnew##v140"}{...}
{viewerjumpto "v1.3.1" "yaml_whatsnew##v131"}{...}
{hline}
{cmd:help yaml what's new}{right:{bf:version 3.0.1}}
{hline}

{title:What's New in yaml}

{pstd}
{it:Return to {help yaml:main help file}}
{p_end}


{marker v301}{...}
{title:Version 3.0.1 (09Dec2026)}

{pstd}
{bf:Quoted values over several lines} {hline 2} a quoted value or list item
that does not close on its line runs on to the closing quote, as YAML reads
it: every line up to the quote is text (a colon, {cmd:- } or {cmd:#} in it
included), a line break becomes a space and each blank line a line break,
and the quotes are stripped ({cmd:''} becomes {cmd:'}). Up to 3.0.0 a
continuation line with a colon was read as a new key, so the value was cut
there; a joined value kept its quotes; a quoted list item was not joined.
YAML writers wrap long values this way (PyYAML at 80 characters). All three
readers are fixed: the default parser, {opt fastread} and {opt bulk} (#61).

{pstd}
A quote that never closes, or is cut off by a line no deeper than its key,
is not valid YAML; such a value is kept as written, as before.


{marker v300}{...}
{title:Version 3.0.0 (08Dec2026)}

{pstd}
{bf:fastread returns the default parser's output} {hline 2} the {opt fastread}
parser is rewritten as the canonical parser in Mata. It returns the same
variables ({cmd:key value level parent type}), the same keys and the same
rows, with {cmd:r(n_keys)} and {cmd:r(max_level)}, and is many times faster.
Up to 2.1.0 it had a layout of its own ({cmd:key field value list line}).
{bf:Code that used fastread's old variables must change.} {opt fields()}
now filters as in the default parser; {opt listkeys()} keeps list items only
under the named lists. {opt rawkeys} is accepted.

{pstd}
{bf:Major version} {hline 2} only {opt fastread}'s output changes; the
default parser, {cmd:yaml write} and the other subcommands are as in 2.1.0.
Each key is {cmd:parent}, an underscore and the leaf name, so the old
{cmd:field} variable is

{phang2}{cmd:. gen field = cond(parent == "", key, substr(key, strlen(parent) + 2, .))}{p_end}

{pstd}
and the old {cmd:key} (the nearest section) is now {cmd:parent}, flattened
from the top.

{pstd}
{bf:Backticks} {hline 2} as the default parser since 2.1.0, {opt fastread}
reads a line with a backtick or a double quote followed by a single quote;
before, it stopped with r(132). Lists of mappings, which it refused, are read
as {cmd:list_map} rows. Lines longer than 32,768 characters are read whole.

{pstd}
{bf:cache()} {hline 2} a cache hit returned no rows (in every parser); it
now returns the cached rows with the {cmd:r(n_keys)} and {cmd:r(max_level)}
of the read that filled the cache. A read is served from the cache only when
the options that change the rows match. {cmd:r(n_keys)} with {opt fastread}
now counts keys before {opt fields()} and {opt listkeys()} filter them, as in
the default parser.

{marker v210}{...}
{title:Version 2.1.0 (04Dec2026)}

{pstd}
{bf:yaml write quotes what plain YAML would misread} {hline 2} until now
{cmd:yaml write} wrote each value and key as it is. A value such as
{cmd:Foundational skills: numeracy} or {cmd:[DRAFT] Hazard exposure} gave a
file that no other YAML parser accepts. {cmd:yaml read} is lenient in the
same places, so the package's own round trip did not show it. Values and
keys that are not safe as plain scalars are now single-quoted, with any
{cmd:'} doubled; a value with line breaks is written as a block scalar.
Values that were already safe are written byte-for-byte as before.

{pstd}
{bf:Types survive a round trip} {hline 2} a quoted {cmd:'1.0'}, {cmd:'007'}
or {cmd:'yes'} is read as a string, and is now written back quoted. Before,
it was written unquoted and came back as a number or a boolean. A quoted
empty string ({cmd:''}) is read as an empty string and written back as
{cmd:''}; before, it became a parent and was written as null.

{pstd}
{bf:Reading what is written} {hline 2} inside single quotes a doubled quote
is now one quote ({cmd:'it''s'} is {cmd:it's}) in all three parsers. A line
that opens with a single-quoted key is split after the closing quote, so a
key may contain a colon. {bf:This changes what is read} from a file that has
{cmd:''} inside single quotes, or a quoted empty value.

{pstd}
{bf:Backticks and quote pairs} {hline 2} the canonical parser now reads a
line that contains a backtick (comments included), or a double quote
followed by a single quote. Before, one such line stopped the whole read
with r(132). Lines are handled in Mata and never expanded as macros.

{pstd}
{bf:rawkeys} {hline 2} new option of {cmd:yaml read}: keys are kept as
written, with no folding of spaces, hyphens and dots to underscores, so
codes used as keys ({cmd:PV_CHLD_DPRV-S-L1-HS}, {cmd:SP.POP.TOTL}) can be
written back unchanged.

{pstd}
{bf:Testing} {hline 2} the written file is now also read by an outside
parser (PyYAML, through Stata's Python) in the QA suite, and the catalog
round-trip test compares types as well as values.

{marker v201}{...}
{title:Version 2.0.1 (06Aug2026)}

{pstd}
{bf:scalars() quote safety} {hline 2} {cmd:yaml write, scalars()} now writes
string scalars whose values contain double quotes. Previously the scalar
line used plain quotes, so such a value terminated the write with r(198)
and left a truncated file on disk.

{marker v200}{...}
{title:Version 2.0.0 (26Jul2026)}

{pstd}
{bf:Sequences of mappings} {hline 2} The canonical parser now supports list
items that are themselves mappings ({cmd:- key: value} with further keys
nested under the item), in either indentation style {hline 2} the {cmd:-}
written flush with the parent key (the default emitted by many YAML writers)
or indented beneath it {hline 2} as used by harmonization maps and CI
configuration. Each item is stored as a structural row {it:list}_N (type
{cmd:list_map}) with its keys as children; {cmd:yaml write} regenerates the
dash form; nested mappings under items are supported. The {cmd:bulk} and
{cmd:fastread} parsers reject such items with an explicit error.
{p_end}

{pstd}
{bf:Colon paths} {hline 2} {cmd:yaml get} and {cmd:yaml list} accept
multi-level colon paths: {cmd:a:b:c} addresses the flattened key {cmd:a_b_c};
the parent/key split is made at the last colon.
{p_end}

{pstd}
{bf:One quoting rule} {hline 2} In all parse modes, surrounding quotes are
stripped only when the first and last characters are the same quote
character; quoted values are always typed string; escape sequences are kept
literal.
{p_end}

{pstd}
{bf:Write fidelity} {hline 2} {cmd:yaml write} emits boolean rows as
{cmd:true}/{cmd:false} and null rows as an empty value, so a read-write
cycle preserves YAML literals.
{p_end}

{pstd}
{bf:Reproducible output} {hline 2} {cmd:yaml write} no longer stamps a
wall-clock {cmd:# Date:} line in the header by default, so a written file is
byte-for-byte reproducible across runs. The new {opt timestamp} option
restores the date line, and {opt noheader} omits the header comment entirely.
{p_end}

{pstd}
{bf:Fixes} {hline 2} {cmd:yaml describe} now shows each row by its leaf name, so
the tree mirrors the source file: a key under {cmd:database:} prints as
{cmd:host:} rather than {cmd:database_host:}. The indentation already carries
the path, so repeating the flattened prefix at every level was redundant.
{cmd:yaml write, scalars()} now writes the named scalars:
the existence guard was a bare {cmd:scalar} {it:name}, which is not a validity
test and fails even when the scalar is defined, so every scalar was skipped and
only the header was written. String scalars are emitted as well.
The {opt stata} option of {cmd:yaml list} now returns a
usable compound-quoted list: the final trim wrapped the quoted list in plain
double quotes, collapsing {cmd:r(keys)}/{cmd:r(values)} to a single backtick, so
a {cmd:foreach} over the result iterated once on an invalid name.
{cmd:yaml list, children} again returns bare child
names as documented (regression in the modular refactor); {cmd:noheader} is
recognized again and now suppresses all output; the parent filter no longer
ignores its argument; {cmd:yaml list} returns {cmd:r(found)}; scalar-leaf
{cmd:yaml get} returns {cmd:r(value)}; fast-read {cmd:yaml read} returns
{cmd:r(n_keys)}; a whole-node {cmd:yaml get} on a block sequence of scalars
returns the space-joined items in {cmd:r(value)} instead of erroring.
{p_end}


{marker v192}{...}
{title:Version 1.9.2 (22Feb2026) {hline 2} Parser parity fixes}

{pstd}
{bf:List-item quote stripping} {hline 2} The canonical parser now strips surrounding
quotes from YAML list item values, matching the Mata bulk parser behavior.
Previously, values like {cmd:"Climate Change"} retained their quotes in canonical
mode but not in bulk mode.
{p_end}

{pstd}
{bf:Sibling parent_stack fix} {hline 2} Fixed parent_stack contamination where
adjacent parent keys at the same indent level (e.g., {cmd:topic_ids:} followed by
{cmd:topic_names:}) could produce incorrect field names. Both canonical and Mata
bulk parsers now correctly restore the parent context for sibling keys.
{p_end}


{marker v190}{...}
{title:Version 1.9.0 (20Feb2026) {hline 2} Indicators preset}

{pstd}
{bf:Indicators Preset} {hline 2} One-step shortcut for parsing wbopendata and
unicefdata indicator metadata YAML files. Automatically enables {cmd:bulk}
and {cmd:collapse} with standard field selection.
{p_end}

{phang2}{cmd:. yaml read using indicators.yaml, indicators replace}{p_end}


{marker v180}{...}
{title:Version 1.8.0 (20Feb2026) {hline 2} Collapse filter options}

{pstd}
{bf:Collapse Filters} {hline 2} Added {cmd:colfields()} to filter collapsed
output to specific field names (semicolon-separated), and {cmd:maxlevel()}
to limit collapsed columns by nesting depth. Designed for large indicator
metadata catalogs.
{p_end}

{pstd}
Added FEAT-09 test for collapse filter options.
{p_end}


{marker v170}{...}
{title:Version 1.7.0 (20Feb2026) {hline 2} Mata bulk-load and collapse}

{pstd}
{bf:Bulk Parser} {hline 2} Added {cmd:bulk} option for high-performance
Mata-based YAML parsing. Combined with {cmd:collapse}, produces wide-format
output with one row per top-level key. Added {cmd:strl} option for values
exceeding 2045 characters.
{p_end}

{pstd}
Added FEAT-05 and FEAT-06 tests for bulk and collapse features.
{p_end}


{marker v160}{...}
{title:Version 1.6.0 (18Feb2026)}

{pstd}
Mata {cmd:st_sstore()} for embedded quote safety in canonical parser.
Block scalar support ({cmd:|}, {cmd:>}) in canonical parser.
Continuation lines for multi-line scalars.
{p_end}


{marker v151}{...}
{title:Version 1.5.1 (18Feb2026)}

{pstd}
{bf:Bug Fixes}
{p_end}

{phang2}BUG-1: Fixed {cmd:last_key} assignment for leaf keys in {cmd:yaml read};
list items after a leaf key now reference the correct parent.{p_end}

{phang2}BUG-2: Fixed {cmd:parent_stack} update after storing parent keys in
{cmd:yaml read}; nested hierarchy tracking is now correct.{p_end}

{phang2}BUG-3: Fixed return value propagation from frame context in {cmd:yaml get}
and {cmd:yaml list}; {cmd:r()} values now persist after the frame block exits.{p_end}

{pstd}
{bf:Enhancements}
{p_end}

{phang2}Added subcommand abbreviations: {cmd:desc} for {cmd:describe},
{cmd:frame} for {cmd:frames}, {cmd:check} for {cmd:validate}.{p_end}

{phang2}Improved error messages: empty and unknown subcommands now list all
valid subcommands.{p_end}

{phang2}Added {cmd:yaml_examples.sthlp} with comprehensive usage examples.{p_end}

{phang2}Added regression tests REG-01, REG-02, REG-03 to the QA runner.{p_end}


{marker v150}{...}
{title:Version 1.5.0 (04Feb2026)}

{pstd}
Added canonical early-exit targets and streaming tokenization options.
Index frame materialization for repeated queries (Stata 16+).
Fast-read block-scalar capture and unsupported-feature checks.
File readability and empty-file checks for {cmd:yaml read}.
Benchmark script and performance targets.
{p_end}


{marker v140}{...}
{title:Version 1.4.0 (04Feb2026)}

{pstd}
Added {cmd:fastread} mode for speed-first parsing of large, regular YAML files.
Added {cmd:fields()} to restrict extraction to specific keys,
{cmd:listkeys()} for list-block extraction in fast-read mode, and
{cmd:cache()} to store parsed output in a frame (Stata 16+).
{p_end}


{marker v131}{...}
{title:Version 1.3.1 (17Dec2025)}

{pstd}
Fixed return value propagation from frame context in {cmd:yaml get} and
{cmd:yaml list}. Fixed hyphen-to-underscore normalization in {cmd:yaml get}
search prefix.
{p_end}


{title:Also see}

{psee}
{space 2}Help: {help yaml}, {help yaml_examples:yaml examples}
{p_end}
