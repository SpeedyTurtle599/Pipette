//
//  EQModalView.swift
//  Pipette
//
//  A modal view for adjusting audio equalizer settings
//

import SwiftUI

struct EQModalView: View {
    @ObservedObject var eqManager: AudioEQManager
    @Environment(\.dismiss) private var dismiss
    
    @State private var showingPresetMenu = false
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            headerView
            
            Divider()
            
            // Main content
            VStack(spacing: 20) {
                // Enable toggle and presets
                controlsRow
                
                // EQ visualization
                eqVisualization
                
                // Frequency sliders
                frequencySliders
                
                // Global gain
                globalGainControl
            }
            .padding(24)
            
            Divider()
            
            // Footer
            footerView
        }
        .frame(width: 600, height: 500)
        .background(Color(nsColor: .windowBackgroundColor))
    }
    
    // MARK: - Header
    
    private var headerView: some View {
        HStack {
            Image(systemName: "waveform")
                .font(.title2)
                .foregroundColor(.accentColor)
            
            Text("Audio Equalizer")
                .font(.title2)
                .fontWeight(.semibold)
            
            Spacer()
            
            Button(action: { dismiss() }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
    }
    
    // MARK: - Controls Row
    
    private var controlsRow: some View {
        HStack(spacing: 16) {
            // Enable toggle
            Toggle(isOn: $eqManager.isEnabled) {
                Label("Enable EQ", systemImage: eqManager.isEnabled ? "checkmark.circle.fill" : "circle")
            }
            .toggleStyle(.switch)
            
            Spacer()
            
            // Preset picker
            Menu {
                ForEach(EQPreset.presets) { preset in
                    Button(action: { eqManager.applyPreset(preset) }) {
                        HStack {
                            Text(preset.name)
                            if eqManager.selectedPreset?.id == preset.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "slider.vertical.3")
                    Text(eqManager.selectedPreset?.name ?? "Custom")
                    Image(systemName: "chevron.down")
                        .font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.1))
                .cornerRadius(6)
            }
            .menuStyle(.borderlessButton)
            
            // Reset button
            Button(action: { eqManager.reset() }) {
                Label("Reset", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(.bordered)
        }
    }
    
    // MARK: - EQ Visualization
    
    private var eqVisualization: some View {
        GeometryReader { geometry in
            ZStack {
                // Background grid
                eqGrid(in: geometry)
                
                // EQ curve
                eqCurve(in: geometry)
                    .stroke(
                        LinearGradient(
                            colors: [.blue, .purple, .pink],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
                    )
                
                // Fill under curve
                eqCurveFill(in: geometry)
                    .fill(
                        LinearGradient(
                            colors: [.blue.opacity(0.3), .purple.opacity(0.2), .pink.opacity(0.1)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
        }
        .frame(height: 100)
        .background(Color.black.opacity(0.2))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
    }
    
    private func eqGrid(in geometry: GeometryProxy) -> some View {
        Canvas { context, size in
            let gridColor = Color.secondary.opacity(0.2)
            
            // Horizontal lines (gain levels)
            for i in 0...4 {
                let y = size.height * CGFloat(i) / 4
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(path, with: .color(gridColor), lineWidth: 0.5)
            }
            
            // Vertical lines (frequency bands)
            for i in 0..<eqManager.bands.count {
                let x = size.width * CGFloat(i) / CGFloat(eqManager.bands.count - 1)
                var path = Path()
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(path, with: .color(gridColor), lineWidth: 0.5)
            }
            
            // Center line (0 dB)
            var centerPath = Path()
            centerPath.move(to: CGPoint(x: 0, y: size.height / 2))
            centerPath.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(centerPath, with: .color(Color.secondary.opacity(0.5)), lineWidth: 1)
        }
    }
    
    private func eqCurve(in geometry: GeometryProxy) -> Path {
        Path { path in
            let width = geometry.size.width
            let height = geometry.size.height
            let bandCount = eqManager.bands.count
            
            // Create control points from band gains
            var points: [CGPoint] = []
            for (index, band) in eqManager.bands.enumerated() {
                let x = width * CGFloat(index) / CGFloat(bandCount - 1)
                let normalizedGain = CGFloat((band.gain - AudioEQManager.minGain) / (AudioEQManager.maxGain - AudioEQManager.minGain))
                let y = height * (1 - normalizedGain)
                points.append(CGPoint(x: x, y: y))
            }
            
            guard points.count >= 2 else { return }
            
            // Use Catmull-Rom spline for smooth interpolation
            path.move(to: points[0])
            
            // Generate many intermediate points using Catmull-Rom
            let segments = 50  // Total curve segments
            for i in 0..<segments {
                let t = CGFloat(i + 1) / CGFloat(segments)
                let point = catmullRomPoint(t: t, points: points)
                path.addLine(to: point)
            }
        }
    }
    
    /// Catmull-Rom spline interpolation for smooth EQ curves
    private func catmullRomPoint(t: CGFloat, points: [CGPoint]) -> CGPoint {
        let n = points.count
        guard n >= 2 else { return points.first ?? .zero }
        
        // Map t to segment
        let scaledT = t * CGFloat(n - 1)
        let segment = Int(scaledT)
        let localT = scaledT - CGFloat(segment)
        
        // Get four control points (with clamping at edges)
        let p0 = points[max(0, segment - 1)]
        let p1 = points[min(n - 1, segment)]
        let p2 = points[min(n - 1, segment + 1)]
        let p3 = points[min(n - 1, segment + 2)]
        
        // Catmull-Rom basis functions
        let t2 = localT * localT
        let t3 = t2 * localT
        
        let x = 0.5 * ((2 * p1.x) +
                       (-p0.x + p2.x) * localT +
                       (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 +
                       (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3)
        
        let y = 0.5 * ((2 * p1.y) +
                       (-p0.y + p2.y) * localT +
                       (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 +
                       (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3)
        
        return CGPoint(x: x, y: y)
    }
    
    private func eqCurveFill(in geometry: GeometryProxy) -> Path {
        var path = eqCurve(in: geometry)
        let width = geometry.size.width
        let height = geometry.size.height
        
        path.addLine(to: CGPoint(x: width, y: height))
        path.addLine(to: CGPoint(x: 0, y: height))
        path.closeSubpath()
        
        return path
    }
    
    // MARK: - Frequency Sliders
    
    private var frequencySliders: some View {
        HStack(spacing: 8) {
            ForEach(eqManager.bands) { band in
                VStack(spacing: 8) {
                    // Gain value
                    Text(String(format: "%+.0f", band.gain))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(gainColor(for: band.gain))
                    
                    // Vertical slider
                    EQSlider(
                        value: Binding(
                            get: { band.gain },
                            set: { eqManager.setBandGain(bandId: band.id, gain: $0) }
                        ),
                        range: AudioEQManager.minGain...AudioEQManager.maxGain
                    )
                    .frame(height: 120)
                    
                    // Frequency label
                    Text(band.label)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
    
    private func gainColor(for gain: Float) -> Color {
        if gain > 0 {
            return .green
        } else if gain < 0 {
            return .red
        } else {
            return .secondary
        }
    }
    
    // MARK: - Global Gain Control
    
    private var globalGainControl: some View {
        HStack(spacing: 16) {
            Image(systemName: "speaker.wave.1.fill")
                .foregroundColor(.secondary)
            
            Slider(
                value: Binding(
                    get: { eqManager.globalGain },
                    set: { eqManager.globalGain = $0 }
                ),
                in: -24...24,
                step: 0.5
            )
            
            Image(systemName: "speaker.wave.3.fill")
                .foregroundColor(.secondary)
            
            Text(String(format: "%+.1f dB", eqManager.globalGain))
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .frame(width: 60, alignment: .trailing)
        }
        .padding(.horizontal, 8)
    }
    
    // MARK: - Footer
    
    private var footerView: some View {
        HStack {
            // Info text
            Text("Adjust frequency bands to customize audio output")
                .font(.caption)
                .foregroundColor(.secondary)
            
            Spacer()
            
            Button("Done") {
                dismiss()
            }
            .keyboardShortcut(.return)
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
    }
}

// MARK: - Custom Vertical EQ Slider

struct EQSlider: View {
    @Binding var value: Float
    let range: ClosedRange<Float>
    
    @State private var isDragging = false
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Track background
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.secondary.opacity(0.2))
                    .frame(width: 6)
                
                // Center line indicator
                Rectangle()
                    .fill(Color.secondary.opacity(0.5))
                    .frame(width: 12, height: 1)
                    .offset(y: 0)
                
                // Fill from center
                let centerY = geometry.size.height / 2
                let thumbY = thumbPosition(in: geometry)
                let fillHeight = abs(centerY - thumbY)
                let fillOffset = value >= 0 ? -(fillHeight / 2) : (fillHeight / 2)
                
                RoundedRectangle(cornerRadius: 3)
                    .fill(value >= 0 ? Color.green : Color.red)
                    .frame(width: 6, height: fillHeight)
                    .offset(y: fillOffset)
                
                // Thumb
                Circle()
                    .fill(Color.white)
                    .frame(width: isDragging ? 18 : 14, height: isDragging ? 18 : 14)
                    .shadow(color: .black.opacity(0.3), radius: 2, x: 0, y: 1)
                    .offset(y: thumbY - geometry.size.height / 2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isDragging = true
                        let newValue = valueForPosition(gesture.location.y, in: geometry)
                        value = max(range.lowerBound, min(newValue, range.upperBound))
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
            .animation(.easeOut(duration: 0.1), value: isDragging)
        }
    }
    
    private func thumbPosition(in geometry: GeometryProxy) -> CGFloat {
        let normalizedValue = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return geometry.size.height * (1 - CGFloat(normalizedValue))
    }
    
    private func valueForPosition(_ y: CGFloat, in geometry: GeometryProxy) -> Float {
        let normalizedPosition = 1 - (y / geometry.size.height)
        return range.lowerBound + Float(normalizedPosition) * (range.upperBound - range.lowerBound)
    }
}

// MARK: - Preview

#Preview {
    EQModalView(eqManager: AudioEQManager())
}
