#if os(macOS)
import CLiquidO

/// Mac workshop checks and offscreen rendering for comparison with the native fixtures.
public enum LiquidODiagnostics {
    public static func checkGlass() -> Int32 { GlassRunChecks() }
    public static func checkWave() -> Int32 { WaveRunChecks() }

    public static func snapshot(path: String, frames: Int, glass: Bool = false, tilt: Float = 0) throws {
        try WaveRenderer.snapshot(path: path, frames: frames, glass: glass, tilt: tilt)
    }
}
#endif
