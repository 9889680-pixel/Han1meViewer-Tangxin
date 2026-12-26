import SwiftUI

struct CommentRowView: View {
    let comment: CommentRow

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CachedRemoteImage(urlString: comment.avatarUrl, resizeWidth: 42)
                .frame(width: 42, height: 42)
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(comment.username)
                        .font(.subheadline.weight(.semibold))
                    Text(comment.date)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Text(comment.content)
                    .font(.body)
                    .textSelection(.enabled)

                if let likes = comment.thumbUp, likes > 0 {
                    Label("\(likes)", systemImage: "hand.thumbsup")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
