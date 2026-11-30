| ID | ผล | กรณี |
| --- | --- | --- |
| MB-1a | PASS | persona preview (GET) is mock and does not write |
| MB-1b | PASS | persona load (POST) sets Min Buri profile and mock facts |
| MB-2 | PASS | one message: benefit preview + job search, live AI, mock labels, house question |
| MB-3a | PASS | answer shows household card and does not write before confirm |
| MB-3b | PASS | reject writes nothing |
| MB-3c | PASS | confirm writes once, retry returns the same result, Home (/v1/money) shows the household item |
| MB-4a | PASS | housekeeping and kitchen both shown |
| MB-4b | PASS | kitchen only: no housekeeping left |
| MB-4c | PASS | save then repeat confirm: one task |
| MB-5 | PASS | equipment damaged but house not flooded: no household card, action records house=false |