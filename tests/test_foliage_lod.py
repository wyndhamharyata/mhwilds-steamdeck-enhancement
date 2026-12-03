#!/usr/bin/env python3
"""Check the predictive foliage LOD state machine against the Lua constants."""
import math
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "autorun/SteamDeckEnhancement.lua").read_text()


def constant(name):
    match = re.search(rf"^local {name} = ([\d.]+)$", SOURCE, re.MULTILINE)
    assert match, f"missing constant {name}"
    return float(match.group(1))


COARSE_TURN = constant("TURN_SPEED_COARSE")
EXTREME_TURN = constant("TURN_SPEED_EXTREME")
EXTREME_MOVE = constant("MOVE_SPEED_EXTREME")
COARSE_MOVE = 4.0
COARSE_FRAMES = int(constant("COARSE_FRAMES"))
FINE_HOLD = constant("FINE_HOLD_SECONDS")
BIAS_STEP = constant("BIAS_STEP_SECONDS")
LOOKAHEAD = constant("SETTLE_LOOKAHEAD_SECONDS")
TURNING_BIAS = int(constant("SPEEDTREE_BIAS_TURNING"))

assert EXTREME_TURN > COARSE_TURN > 0
assert BIAS_STEP > 0 and FINE_HOLD > 0 and LOOKAHEAD > 0


def time_to_settle(speed, acceleration):
    return math.inf if acceleration >= -1 else speed / -acceleration


class Controller:
    def __init__(self, fine_bias=2, predictive=True):
        self.fine_bias = fine_bias
        self.predictive = predictive
        self.bias = fine_bias
        self.turn_speed = 0
        self.move_speed = 0
        self.turn_accel = 0
        self.move_accel = 0
        self.fast_frames = 0
        self.slow_since = 0
        self.next_step = 0
        self.predicting = False

    def frame(self, time, degrees_per_second, units_per_second, dt=0.035):
        turn = degrees_per_second * dt
        is_cut = turn > 45 and degrees_per_second > 1200
        turn_speed = 0 if is_cut else self.turn_speed * 0.7 + degrees_per_second * 0.3
        turn_accel = self.turn_accel * 0.7 + (turn_speed - self.turn_speed) / dt * 0.3
        move_accel = self.move_accel * 0.7 + (units_per_second - self.move_speed) / dt * 0.3
        self.turn_speed, self.move_speed = turn_speed, units_per_second
        self.turn_accel, self.move_accel = turn_accel, move_accel

        if not self.predictive:
            self.bias = self.fine_bias
            return

        if is_cut:
            self.slow_since = 0
            return

        demanding = (turn_speed > COARSE_TURN and units_per_second > COARSE_MOVE) \
            or turn_speed > EXTREME_TURN or units_per_second > EXTREME_MOVE
        eta = min(time_to_settle(turn_speed, turn_accel), time_to_settle(units_per_second, move_accel))
        self.predicting = eta <= LOOKAHEAD

        self.fast_frames = self.fast_frames + 1 if demanding else 0
        if self.bias < TURNING_BIAS and self.fast_frames >= COARSE_FRAMES and time >= self.next_step:
            self.bias = TURNING_BIAS
            self.fast_frames = 0
            self.slow_since = 0
            self.next_step = time + BIAS_STEP
            return

        if self.bias <= self.fine_bias:
            self.slow_since = 0
            return

        if demanding and not self.predicting:
            self.slow_since = 0
            return

        if self.predicting:
            self.slow_since = time - FINE_HOLD
        elif self.slow_since == 0:
            self.slow_since = time

        if time - self.slow_since < FINE_HOLD or time < self.next_step:
            return

        self.bias = max(self.fine_bias, self.bias - 1)
        self.next_step = time + BIAS_STEP


def run(controller, count, turn, move, start=0):
    for frame in range(count):
        controller.frame(start + frame * 0.035, turn, move)


both = Controller()
run(both, 8, 90, 6)
assert both.bias == TURNING_BIAS, "rotation and translation together must go coarse"

turn_only = Controller()
run(turn_only, 8, 90, 0)
assert turn_only.bias == 2, "camera rotation alone below the extreme must stay fine"

move_only = Controller()
run(move_only, 8, 0, 6)
assert move_only.bias == 2, "translation alone below the extreme must stay fine"

extreme = Controller()
run(extreme, 8, 120, 0)
assert extreme.bias == TURNING_BIAS, "an extreme rotation must go coarse alone"

settling = Controller()
run(settling, 8, 90, 6)
for frame in range(8):
    settling.frame(0.3 + frame * 0.035, 90 - frame * 30, 6 - frame * 2)
assert settling.predicting, "deceleration must predict the stop"
assert settling.bias < TURNING_BIAS, "the fine LOD must load before the camera stops"

cut = Controller()
cut.frame(0, 180, 20)
assert cut.bias == 2, "a camera cut must not go coarse"

static = Controller(predictive=False)
static.frame(0, 120, 20)
assert static.bias == 2, "static mode must ignore motion"

print("foliage LOD state machine ok")
