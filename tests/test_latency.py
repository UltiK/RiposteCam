import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1] / "tools"))
from measure_latency import measure


def test_retrouve_un_delai_connu():
    now, changes = [0.0], [(-9.0, False)]

    def read():  # caméra 60 images/s, délai fixe de 70 ms
        now[0] += 1 / 60
        return 200.0 if [s for t, s in changes if t <= now[0] - 0.070][-1] else 20.0

    d = measure(lambda s: changes.append((now[0], s)), read, clock=lambda: now[0], pause=lambda: 0.3)
    assert len(d) == 30 and all(0.070 <= x <= 0.070 + 1 / 60 + 1e-6 for x in d)
