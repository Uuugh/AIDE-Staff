# Quality rubric (1 to 5)

Run the code checks first. A failed check means no score: fail the task.
Score each line 0, 1 or 2, and quote the evidence for it (a file and line, or command output).

| Criterion | 0 | 1 | 2 |
|---|---|---|---|
| Does what was asked | misses a requirement | all met with a gap | all met |
| Correct on edge cases | a case fails | untested | tested and passing |
| Scope | unrequested changes | small extras | only what was asked |
| Fits the codebase | breaks its conventions | mostly follows | follows |

Quality = 1 + half of the total, rounded down (total 0 to 8 gives 1 to 5).

## Rules
- The grader is not the model that did the work. Reason: judges favor their own output.
- Ignore length and confident wording. Reason: judges favor longer answers.
- Compare two models pairwise on the same task, with names hidden. Then swap the order and judge again. Reason: hidden names stop bias toward a model.
  Call a tie when the two judgements differ. Reason: order changes the result.
- The user checks some scores by hand. Reason: an uncalibrated judge drifts.

Sources: arxiv.org/abs/2306.05685 and arxiv.org/html/2411.15594v6. The criteria and weights are our own and untested.
