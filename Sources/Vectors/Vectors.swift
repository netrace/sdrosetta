// The vector functions of the engine: Apple's where they exist, our stand-ins elsewhere.
// `PORTABLE=1 swift build --scratch-path .build/portable …` uses the stand-ins on the Mac too, to compare them.
#if canImport(Accelerate) && !PORTABLE
@_exported import Accelerate
#else
@_exported import CVectors
#endif
