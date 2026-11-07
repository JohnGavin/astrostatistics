The flipped-search cutoff of the detector search is a signal-to-noise ratio of 95.4: the flipped tail at or below it is noise.
Known minor planets at or brighter than the physical brightness limit explain 51 of the 99 answered top windows (share 0.515), which is at least the bar of 0.5.
The other 48 windows are unexplained. The three hypotheses tested on them ended H8a REFUTED, H8b REFUTED, H8c REFUTED; the poor-orbit test (Amendment 4) ended INDETERMINATE (service) (fewer than 80 percent of a set answered); the probe of the filter (5 of at most 5 requests) ended ACCEPTED-NO-EFFECT.
Amendment 3's combined share is 0.515 against the bar of 0.8; whether a cadence mask is justified: FALSE.

| Fact | Value | Read from |
|---|---|---|
| noise cutoff (flipped search SNR, detector-wide 99th percentile) | 95.4 | plans/ccd_search_threshold.csv: flipped_q99 |
| top windows answered | 99 | flipped_tail_a2_windows.csv: condition TOP, query_ok |
| top windows explained by an asteroid at or brighter than the limit | 51 | flipped_tail_a2_windows.csv: condition TOP, hit |
| share of the answered top windows explained | 0.515 | derived: the two rows above |
| bar of the share the statement tests | 0.5 | config.R: ft_conclusion$explained_bar |
| top windows left unexplained | 48 | derived: answered minus explained |
| Amendment 2 verdict | INDETERMINATE (separation) | flipped_tail_a2_decision.csv: verdict |
| Amendment 3 H8a verdict | REFUTED | flipped_tail_a3_verdicts.csv: verdict |
| Amendment 3 H8b verdict | REFUTED | flipped_tail_a3_verdicts.csv: verdict |
| Amendment 3 H8c verdict | REFUTED | flipped_tail_a3_verdicts.csv: verdict |
| Amendment 3 combined share (hits plus newly explained, over answered) | 0.515 | flipped_tail_a3_share.csv: combined share |
| Amendment 3 mask bar | 0.8 | flipped_tail_a3_share.csv: threshold |
| Amendment 3 cadence mask justified | FALSE | flipped_tail_a3_share.csv: mask justified |
| Amendment 4 verdict | INDETERMINATE (service) | flipped_tail_a4_decision.csv: verdict |
| Amendment 4 reason | fewer than 80 percent of a set answered | flipped_tail_a4_decision.csv: reason |
| probe outcome | ACCEPTED-NO-EFFECT | flipped_tail_a4_probe_decision.csv: outcome |
| probe requests made | 5 | flipped_tail_a4_probe_decision.csv: requests_made |
| probe request cap | 5 | flipped_tail_a4_probe_decision.csv: request_cap |
