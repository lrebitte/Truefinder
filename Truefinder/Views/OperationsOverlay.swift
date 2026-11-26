import SwiftUI

/// Cartões de progresso das cópias e movimentações (canto inferior direito da janela).
struct OperationsOverlay: View {
    @ObservedObject private var operations = FileOperations.shared

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(operations.jobs) { job in
                JobCard(job: job)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .allowsHitTesting(!operations.jobs.isEmpty)
    }
}

private struct JobCard: View {
    @ObservedObject var job: FileJob

    var body: some View {
        if job.isVisible {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(job.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Spacer()
                    Button { job.cancel() } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Cancelar")
                }
                HStack {
                    ProgressView(value: job.fraction)
                    Text("\(Int(job.fraction * 100))%")
                        .font(.system(size: 11).monospacedDigit())
                        .frame(width: 36, alignment: .trailing)
                }
                Text(job.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if !job.currentName.isEmpty {
                    Text(job.currentName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(12)
            .frame(width: 360)
            .background(RoundedRectangle(cornerRadius: 10).fill(.regularMaterial))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
