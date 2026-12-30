// JustNoiseWidgetLiveActivity.swift

import ActivityKit
import WidgetKit
import SwiftUI

@available(iOSApplicationExtension 16.1, *)
struct JustNoiseWidgetLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionAttributes.self) { context in
            LockScreenActivityView(
                modeName: context.attributes.modeName,
                startDate: context.state.startDate,
                modeLight: context.attributes.modeLight,
                finalDuration: context.state.finalDuration
            )
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
        }
        dynamicIsland: { context in
            DynamicIsland(
                expanded: {
                    DynamicIslandExpandedRegion(.bottom) {
                        HStack(spacing: 16) {
                            Image("zap_button")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 56, height: 56)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(context.attributes.modeName)
                                    .font(.caption.weight(.semibold))
                                    .textCase(.uppercase)
                                    .tracking(1)
                                    .foregroundStyle(Color(white: 0.72))
                                    .lineLimit(1)
                                Text(elapsedSince: context.state.startDate, finalDuration: context.state.finalDuration)
                                    .font(.custom("Technology-Bold", size: 44))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(white: 0.96))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                    }
                },
                compactLeading: {
                    Image(systemName: context.state.endedAt == nil ? "bolt.fill" : "checkmark")
                        .font(.system(size: 14))
                        .foregroundStyle(Color(white: 0.96))
                },
                compactTrailing: {
                    Text(elapsedSince: context.state.startDate, finalDuration: context.state.finalDuration)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(white: 0.96))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(width: 58)
                },
                minimal: {
                    if context.state.endedAt == nil {
                        Image("zap_button")
                            .renderingMode(.original)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "checkmark")
                    }
                }
            )
            .widgetURL(URL(string: "justnoise://session"))
            .keylineTint(.clear)
        }
    }
}
