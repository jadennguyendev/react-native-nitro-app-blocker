import ManagedSettings
import ManagedSettingsUI
import UIKit

class ShieldConfigurationExtension: ShieldConfigurationDataSource {
  // Replaced by the config plugin at prebuild.
  private let defaultTitle = "SHIELD_TITLE_PLACEHOLDER"
  private let defaultSubtitle = "SHIELD_SUBTITLE_PLACEHOLDER"
  private let defaultPrimaryButton = "SHIELD_PRIMARY_BUTTON_PLACEHOLDER"
  private let defaultSecondaryButton = "SHIELD_SECONDARY_BUTTON_PLACEHOLDER"
  private let liftingTitle = "SHIELD_TEMP_UNLOCK_TITLE_PLACEHOLDER"
  private let liftingSubtitle = "SHIELD_TEMP_UNLOCK_SUBTITLE_PLACEHOLDER"
  private let liftingButton = "SHIELD_TEMP_UNLOCK_BUTTON_PLACEHOLDER"
  private let primaryButtonColor = UIColor(red: SHIELD_PRIMARY_R_PLACEHOLDER, green: SHIELD_PRIMARY_G_PLACEHOLDER, blue: SHIELD_PRIMARY_B_PLACEHOLDER, alpha: 1.0)
  private let backgroundColor: UIColor? = SHIELD_BG_COLOR_PLACEHOLDER
  private let blurStyle: UIBlurEffect.Style? = SHIELD_BLUR_STYLE_PLACEHOLDER
  private let titleColor = UIColor(red: SHIELD_TITLE_R_PLACEHOLDER, green: SHIELD_TITLE_G_PLACEHOLDER, blue: SHIELD_TITLE_B_PLACEHOLDER, alpha: 1.0)
  private let subtitleColor = UIColor(red: SHIELD_SUBTITLE_R_PLACEHOLDER, green: SHIELD_SUBTITLE_G_PLACEHOLDER, blue: SHIELD_SUBTITLE_B_PLACEHOLDER, alpha: 1.0)
  private let buttonLabelColor = UIColor(red: SHIELD_BUTTON_LABEL_R_PLACEHOLDER, green: SHIELD_BUTTON_LABEL_G_PLACEHOLDER, blue: SHIELD_BUTTON_LABEL_B_PLACEHOLDER, alpha: 1.0)

  private var icon: UIImage? {
    UIImage(named: "shield-icon", in: Bundle(for: type(of: self)), compatibleWith: nil)
  }

  private func makeConfiguration(appName: String) -> ShieldConfiguration {
    let store = AppBlockerStore()
    if (store?.remainingSeconds() ?? 0) > 0 {
      return ShieldConfiguration(
        backgroundBlurStyle: blurStyle,
        backgroundColor: backgroundColor,
        icon: icon,
        title: ShieldConfiguration.Label(text: liftingTitle, color: titleColor),
        subtitle: ShieldConfiguration.Label(text: liftingSubtitle, color: subtitleColor),
        primaryButtonLabel: ShieldConfiguration.Label(text: liftingButton, color: buttonLabelColor),
        primaryButtonBackgroundColor: primaryButtonColor,
        secondaryButtonLabel: nil
      )
    }

    let text = store?.shieldText
    let secondary = text.map { $0.secondaryButton } ?? (defaultSecondaryButton.isEmpty ? nil : defaultSecondaryButton)
    return ShieldConfiguration(
      backgroundBlurStyle: blurStyle,
      backgroundColor: backgroundColor,
      icon: icon,
      title: ShieldConfiguration.Label(text: text?.title ?? defaultTitle, color: titleColor),
      subtitle: ShieldConfiguration.Label(
        text: (text?.subtitle ?? defaultSubtitle).replacingOccurrences(of: "{appName}", with: appName),
        color: subtitleColor
      ),
      primaryButtonLabel: ShieldConfiguration.Label(text: text?.primaryButton ?? defaultPrimaryButton, color: buttonLabelColor),
      primaryButtonBackgroundColor: primaryButtonColor,
      secondaryButtonLabel: secondary.map { ShieldConfiguration.Label(text: $0, color: subtitleColor) }
    )
  }

  override func configuration(shielding application: Application) -> ShieldConfiguration {
    makeConfiguration(appName: application.localizedDisplayName ?? "")
  }

  override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
    makeConfiguration(appName: application.localizedDisplayName ?? category.localizedDisplayName ?? "")
  }

  override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
    makeConfiguration(appName: webDomain.domain ?? "")
  }

  override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
    makeConfiguration(appName: webDomain.domain ?? "")
  }
}
