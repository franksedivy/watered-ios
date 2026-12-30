# LiquidO

Watered uses a local snapshot of Liquid O Maker at commit `081bdf0611d4611a2abab690ebef5f644c464e29`. Separate package directories let Xcode open both projects at once. The snapshot includes the package manifest, sources, LiquidFun core, notices and reference fixture. It omits upstream documentation, CMake files and browser examples.

Develop the simulation in Liquid O Maker. To refresh, export the same files from the next reviewed commit into a clean directory, compare against this snapshot and review additions and deletions before replacing it. The Today switch is available in Debug under Profile → Developer Tools.

## Watered progress prototype

This copy adds `ParticleSettings(progress:)` and a calibrated particle grid to the original snapshot. Preserve those changes when refreshing. The viscous preset uses radius 0.04 and three particle iterations. Its target is settled upright height as a fraction of the full display. Individual particles limit precision near zero. Changing progress replaces the grid. Empty, unknown and nonpositive progress skip the view entirely. The existing glass checks include the upright height regression.
