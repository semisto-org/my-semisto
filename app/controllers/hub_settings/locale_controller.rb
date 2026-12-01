module HubSettings
  # 4.4 (reste) — l'édition de `default_locale` : la langue que voit un membre
  # SANS préférence personnelle (cascade user → hub → fr, ApplicationController
  # #switch_locale). Whitelist stricte sur les locales réellement livrées.
  class LocaleController < BaseController
    def update
      locale = params.dig(:hub, :default_locale).to_s
      unless I18n.available_locales.map(&:to_s).include?(locale)
        return redirect_to hub_settings_root_path, alert: t("hub_settings.locale.invalide")
      end
      current_hub.update!(default_locale: locale)
      redirect_to hub_settings_root_path, notice: t("hub_settings.locale.mise_a_jour")
    end
  end
end
