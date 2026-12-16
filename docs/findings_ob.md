# OB: oracle localization + LLM-extracted structure

OB gives the agent the gold location (as O) plus the structure block that B's LLM extraction
produces for that gold span. It separates the two parts of B: where to look (O vs A) and what the
extracted structure adds when the location is already right (OB vs O). Resolve rates over 2 repeats
× 30 tasks; differences per task, paired sign-flip p (unadjusted, exploratory).

| model | A | L | B | C | O | OC | OB | OB−O | OB−B | OB−OC | OB−A |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Qwen3.5-9B | .217 | .283 | .383 | .300 | .267 | .333 | .283 | +.017 (1.00) | −.100 (.19) | −.050 (.64) | +.067 (.35) |
| Gemma-4-12B | .133 | .233 | .250 | .217 | .267 | .267 | .300 | +.033 (.78) | +.050 (.64) | +.033 (.72) | +.167 (<.01) |
| gpt-oss-120b | .267 | .250 | .317 | .283 | .367 | .317 | .417 | +.050 (.66) | +.100 (.21) | +.100 (.18) | +.150 (.08) |
| Gemma-4-31B | .500 | .617 | .600 | .550 | .633 | .633 | .550 | −.083 (.25) | −.050 (.62) | −.083 (.23) | +.050 (.59) |

## Reading
1. **With the right location, the extracted structure adds little.** OB−O is +.02 to +.05 for the
   three smaller models and −.08 for Gemma-4-31B, none near significance. For the strongest model
   the extra block, if anything, hurts slightly (OB 33/60 vs O 38/60). The structure block is not a strong lever on its own.
2. **The 9B's B gain is not "right location + structure".** For the 9B, B (own localization +
   structure) beats OB (gold localization + structure) by .10. Its own localization is mostly wrong
   (file hit@1 low), yet B is its best arm. What B adds for this model is the localization phase
   itself: it reads code, writes down functions, and gets a structure block about code it found;
   the agent then works more carefully (higher precision of submissions). The oracle arms skip that phase.
3. **For Gemma-12B and gpt-oss the gain is mostly the location.** OB−A is the largest effect for
   both (+.167 and +.150), but most of it is already in O−A (+.133, +.100).

Limitation: 60 episodes per arm; the differences in (1) are within noise, so "adds little" means no
detectable effect at this size, not evidence of no effect. OB is not yet SWE-ABS graded.
