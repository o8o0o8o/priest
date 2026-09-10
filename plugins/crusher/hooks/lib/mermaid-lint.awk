# mermaid-lint.awk — refuse a Mermaid fence that GitHub will not render.
#
# Reads markdown (or a bare .mmd, with -v raw=1) on stdin. Writes one line per
# finding to stdout: "<line>\t<rule>\t<message>". Exit status is not used; the
# caller counts the lines.
#
# WHY THIS EXISTS, and why it lints the DECODED text. A run shipped a PR whose
# `## Change diagram` was a parse error on GitHub. The block was authored with
# `&quot;` around a code fragment, on the reasoning that Mermaid renders HTML in
# labels. It does — but the escape Mermaid understands is `#quot;`, and, more to
# the point, GitHub decodes HTML entities in the fence BEFORE handing it to
# Mermaid. So `className=&quot;&quot;` reached the parser as `className=""`: a
# bare quote that closed the label early, reported as `got 'STR'`.
#
# The debugging of that failure is the second half of the lesson and the reason
# this is a linter rather than a parser call. A harness ran `mermaid.parse()` on
# the text AS AUTHORED, which passes — Mermaid never decodes entities, only the
# host does — so the check disagreed with production on exactly the character
# under suspicion, and it disagreed while printing PASS. Testing a component in
# isolation when the defect lives in the seam between two components is how a
# green check ships a broken diagram. Every rule below therefore runs against
# the text as the PARSER will see it, decode step included.
#
# RULES. Each one is a definite Mermaid or host error, never a style opinion —
# the failure mode of a blocking check is a false positive, after which someone
# turns it off and the class comes back.
#
#   quote-entity      An entity that decodes to `"` — `&quot;`, `&#34;`,
#                     `&#x22;`. Always a finding, and the narrowest rule that
#                     still catches the shipped bug. It fires even when the
#                     decoded line happens to parse, because `A[&quot;x&quot;]`
#                     silently stops displaying quotes and starts USING them as
#                     syntax, which is a wrong render rather than an error.
#                     Entities that decode to `<`, `>`, `&`, `'` or a space are
#                     NOT flagged: six tracked files in this repo use them and
#                     render correctly, so flagging them would make this a check
#                     someone switches off. That is why the rule is keyed to the
#                     decoded character and not to the presence of an entity —
#                     the first version of this linter blocked all six.
#   unclosed-subgraph `subgraph` without its `end`. Flowcharts only, because
#                     `end` closes loop/alt/opt in a sequence diagram and a
#                     `{ }` state block in the others, so the count means
#                     nothing there.
#   unterminated-quote  A `"` with no closing `"` on the same line. Mermaid
#                     labels do not span lines.
#   text-after-label  A closed label quote followed by something other than a
#                     shape terminator. This is the entity bug's actual
#                     signature: `A["x""y"]` ends the label at the second quote
#                     and then meets `"y"` where the parser wants `]`.
#   unbalanced-bracket  `[` `(` `{` counts that do not match on one line,
#                     counted outside quoted spans.
#
# NOT LINTED, on purpose: a `---` … `---` frontmatter block at the START of a
# fence (YAML, not diagram source — `title: "a [thing]"` would trip both the
# quote walk and the bracket count) and the interior of a multi-line `A@{ … }`
# shape block (not line-structured, so a per-line bracket count is meaningless
# there). An unterminated `@{` does stop the scan for the rest of the fence; that
# fence is already invalid Mermaid, so the diagram fails either way — unlike the
# frontmatter case, where the diagram was VALID and the check went quiet.
#
# The last three are flowchart-only for the same reason as `unclosed-subgraph`:
# a sequence diagram's `Note over A: "x" and y` is legal free text that would
# trip `text-after-label`, and a class diagram's `class Foo {` legally spans
# lines. Narrower and right beats wider and switched off.

# `note` is a file-scope suffix set per line by lint_block; it is empty unless
# the line carries an entity.
function emit(ln, rule, msg) {
  printf "%d\t%s\t%s%s\n", ln, rule, msg, (rule == "quote-entity" ? "" : note)
}

# Decode what the markdown host decodes, in the host's order: numeric and named
# character references first, `&amp;` LAST so `&amp;lt;` lands on `&lt;` rather
# than on `<`. The `\\&` in each replacement is a literal ampersand — a bare `&`
# there would mean "the matched text".
function decode(s) {
  gsub(/&quot;/, "\"", s);            gsub(/&#0*34;/, "\"", s)
  gsub(/&#[xX]0*22;/, "\"", s)
  gsub(/&apos;/, "'", s);             gsub(/&#0*39;/, "'", s)
  gsub(/&lt;/, "<", s);               gsub(/&#0*60;/, "<", s)
  gsub(/&gt;/, ">", s);               gsub(/&#0*62;/, ">", s)
  gsub(/&nbsp;/, " ", s)
  gsub(/&amp;/, "\\&", s)
  return s
}

# One pass over a decoded line, quote-aware. Quoted spans are opaque: a `[` or a
# `(` inside one is label text, not structure.
function scan(s, ln,    n, i, j, k, c, rest, after, sq, rd, cu) {
  n = length(s); i = 1; sq = 0; rd = 0; cu = 0
  while (i <= n) {
    c = substr(s, i, 1)
    if (c == "\"") {
      j = index(substr(s, i + 1), "\"")
      if (j == 0) {
        emit(ln, "unterminated-quote", "a label quote is never closed on this line; Mermaid labels do not span lines")
        return
      }
      # `index` is relative to the substring that starts at i+1, so the
      # closing quote sits at (i+1)+j-1 in the whole line.
      k = i + j
      rest = substr(s, k + 1)
      sub(/^[ \t]+/, "", rest)
      # A closed label may be followed by a shape terminator, an edge, a
      # separator or a comment. The two things it may NOT be followed by are
      # another quote and bare text: both mean the label ended earlier than the
      # author thought, which is exactly what a stray `"` inside it does.
      after = substr(rest, 1, 1)
      if (after == "\"")
        emit(ln, "text-after-label", "a quote directly follows a closed label quote — the label ends at the FIRST closing quote and the parser then meets a string where it wants a shape terminator")
      else if (after ~ /[a-zA-Z0-9]/)
        emit(ln, "text-after-label", "bare text follows a closed label quote — quote the WHOLE label rather than a span inside it")
      i = k + 1
      continue
    }
    if      (c == "[") sq++
    else if (c == "]") sq--
    else if (c == "(") rd++
    else if (c == ")") rd--
    else if (c == "{") cu++
    else if (c == "}") cu--
    i++
  }
  if (sq != 0 || rd != 0 || cu != 0)
    emit(ln, "unbalanced-bracket", "brackets do not balance on this line (square " sq ", round " rd ", curly " cu ", counted outside quotes)")
}

function lint_block(from, to,    i, ln, s, d, kind, subs, ends, flow, w, fm_end, atblk) {
  # The diagram type decides which rules apply. It is the first line that is not
  # blank, not a `%%` comment and not a `---` frontmatter fence.
  # A `---` … `---` frontmatter block is SKIPPED rather than merely tolerated. It
  # used to fall through as content, so `config:` became the diagram type, `flow`
  # went false, and every flowchart rule switched itself off — the fence linted
  # clean while carrying the exact defect this file exists to catch. A check that
  # quietly stops checking is worse than one that is absent.
  # Resolve the frontmatter's extent FIRST, as a half-open range, rather than
  # toggling a flag as the lines go by. Mermaid only honours frontmatter at the
  # very start of a fence, and a toggle would let a stray `---` anywhere in the
  # diagram skip everything after it — re-creating, one level down, the silent
  # disable this whole branch exists to prevent. An UNTERMINATED `---` resolves
  # to no frontmatter at all, so those lines get scanned rather than skipped.
  fm_end = 0
  for (i = from; i <= to; i++) {
    if (L[i] ~ /^[ \t]*$/) continue
    if (L[i] ~ /^[ \t]*---[ \t]*$/)
      for (w = i + 1; w <= to; w++)
        if (L[w] ~ /^[ \t]*---[ \t]*$/) { fm_end = w; break }
    break
  }

  kind = ""
  for (i = fm_end + 1; i <= to && kind == ""; i++) {
    s = L[i]
    if (s ~ /^[ \t]*$/)  continue
    if (s ~ /^[ \t]*%%/) continue
    w = s; sub(/^[ \t]+/, "", w); sub(/[ \t].*$/, "", w)
    kind = w
  }
  flow = (kind ~ /^(flowchart|graph)/)

  subs = 0; ends = 0; atblk = 0
  for (i = fm_end + 1; i <= to; i++) {
    ln = N[i]
    s  = L[i]
    if (s ~ /&(quot|#0*34|#[xX]0*22);/)
      emit(ln, "quote-entity", "an entity here decodes to a bare `\"` — the markdown host decodes before Mermaid parses, and Mermaid never decodes entities itself, so this reaches the parser as a quote and not as one; paraphrase the label, or use Mermaid's own `#quot;`")

    # Any entity on the line changes what the parser sees, so a finding below is
    # much easier to act on with that said out loud.
    note = (s ~ /&([a-zA-Z]+|#[0-9]+|#[xX][0-9a-fA-F]+);/) \
      ? " (this line also carries an HTML entity, which the host decodes before Mermaid parses — lint the DECODED text, not this text)" : ""

    d = decode(s)
    if (!flow) continue
    if (d ~ /^[ \t]*subgraph([ \t]|$)/) subs++
    if (d ~ /^[ \t]*end[ \t]*;?[ \t]*$/) ends++
    if (d ~ /^[ \t]*%%/)                continue
    # Mermaid v11's `A@{ shape: rect }` may span lines, and a per-line bracket
    # count reads its opening `{` and closing `}` as two unbalanced lines. The
    # single-line form still scans normally — it carries both braces.
    if (atblk)                    { if (d ~ /\}/) atblk = 0; continue }
    if (d ~ /@\{/ && d !~ /\}/) { atblk = 1; continue }
    # Directives carry their own quoting rules (`click A href "u" "tip"`), so the
    # line scan would false-positive on them.
    if (d ~ /^[ \t]*(click|style|classDef|class|linkStyle|accTitle|accDescr|title|direction)([ \t]|$)/) continue
    scan(d, ln)
  }
  note = ""   # a block-level finding must not inherit the last line's note
  # BOTH directions. A stray `end` with no `subgraph` is as much a parse error as
  # a missing one, and `subs > ends` let it through.
  if (flow && subs > ends)
    emit(N[from], "unclosed-subgraph", "the fence opens " subs " subgraph(s) and closes " ends " — every `subgraph` needs its own `end`")
  else if (flow && ends > subs)
    emit(N[from], "unclosed-subgraph", "the fence closes " ends " block(s) but opens only " subs " subgraph(s) — a stray `end`")
}

BEGIN { nl = 0; inblk = 0; fence = "" }

# A CRLF file left `\r` on the end of every line, which broke the `end` anchor and
# so reported a closed subgraph as unclosed. Strip it once, for every rule below.
{ sub(/\r$/, "") }

raw == 1 { nl++; L[nl] = $0; N[nl] = NR; next }

!inblk && /^[ \t]*```+[ \t]*[mM]ermaid[ \t]*$/ {
  inblk = 1; nl = 0; fence = $0; start = NR; next
}
inblk && /^[ \t]*```+[ \t]*$/ {
  if (nl > 0) lint_block(1, nl)
  inblk = 0; nl = 0; next
}
inblk { nl++; L[nl] = $0; N[nl] = NR; next }

END {
  if (raw == 1) { if (nl > 0) lint_block(1, nl); exit 0 }
  if (inblk) {
    emit(start, "unclosed-fence", "a ```mermaid fence is never closed — everything below it renders as code, not as a diagram")
    if (nl > 0) lint_block(1, nl)
  }
}
