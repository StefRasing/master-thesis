# Phalcon batch plots

Regenerate from the repository root with:

```sh
julia --project=. experiments/plot_phalcon_batch.jl
```

Optional positional arguments select the snapshot and output directories. Add --bounds to display best/worst repetition envelopes. Each figure is exported as SVG, PDF, and PNG.

The dataset contains five repetitions of 449 strings folds and 755 bitvector folds for each property cap (5, 10, 20, 40). Population size is 100, the property enumeration budget is 10,000, and the timeout is 1,800 seconds per fold. The loader verifies identities, complete fold/run coverage, and matched test splits across caps and repetitions.

Performance curves show mean fold accuracy across repetitions against each fold's own cost. Solid lines show held-out success and dotted lines show training success. Bounds are disabled by default. When enabled, failed repetitions have infinite solve cost.

The property enumeration histogram counts each recorded batch invention attempt once. It uses the earliest enumeration index among selected 1-agreement properties, with a separate no-hit bin. Searches that finish before property invention are excluded. Batch Phalcon enumerates the whole budget and ranks distinct agreement patterns, so this index describes the first selected hit, rather than the stopping point of enumeration.

Timing bars show mean logged time per fold across all repetitions, including zero for skipped phases. Batch phases are initial sampling, property invention, and guided program search. Logged phase durations may exclude interrupted phases and overhead.

The final histogram counts properties installed for held-out-solved fold-runs, pooled over all five repetitions.

Default Phalcon is included from data/phalcon_ablation/daic-uncapped-20261112-pop100. It uses population 100, a 1,800-second timeout, 10,000 property evaluations per invention round, and uncapped property rounds. All problem/fold/repetition identities and held-out indices are checked against the batch records.

The invention histogram counts each default Phalcon invention round as an attempt, while each batch contributes at most one attempt. Their raw attempt counts therefore reflect different numbers of rounds. Timing aggregates logged durations into initial search, total invention, and all subsequent search. The properties-used histogram groups counts of 21 and above in a final 21+ bin.

Both performance graphs include one horizontal reference line per benchmark for default Phalcon's held-out accuracy using at most one property. Each level is computed from the matched default records as the mean fold accuracy over the five repetitions. The at-most-one level includes zero-property solves.

Figures 06 and 07 compare each batch cap separately with default Phalcon on their shared held-out solves. Records are paired by problem, fold, and repetition after verifying identical held-out indices. Each panel conditions on both methods passing all test examples in that fold-run. Curves are cumulative percentages of this shared subset, normalized separately per repetition and averaged over five repetitions, so both curves end at 100%. Panel n is the shared fold-run count pooled across repetitions. Different batch caps have different shared subsets. The companion shared_solves_summary.tsv reports paired faster/fewer counts on the same subsets.

Accuracy figures use horizontal two-domain layouts with aligned method rows beneath each panel. Rows show test / training percentages to one decimal and sort by decreasing test accuracy, then training accuracy. Default Phalcon uses brown #7A3D16 and a diamond marker. Solid curves represent test success and dashed curves training success. This convention applies to future experiment forks. Shared-solve figures are now exported separately for each batch cap as 06_*_batchN and 07_*_batchN, retaining their paired subsets and mean-over-repetition weighting.

The primary accuracy artifact is combined_accuracy_comparison, with time, program enumerations, and aligned final accuracy rows. combined_shared_solves_batchN uses the same layout for each paired shared-solve subset. Both include an empty ARC-AGI-1 column because this snapshot has no matching full-grammar ARC results. Method colors identify all entries, default Phalcon uses the canonical brown diamond, and the shared plotting helpers control axes, timeout annotations, and subtitles. Future result forks should retain this combined layout convention.

The main combined comparison now includes full-grammar ARC results from data/arc_sequence/daic-20261124/results/batch for all four caps, matched against data/phalcon_arc_full_grammar/daic-20261123/results. ARC contains one repetition of 400 tasks per setting. Strings and bitvectors retain five repetitions. Task identities and held-out splits are validated before plotting.
