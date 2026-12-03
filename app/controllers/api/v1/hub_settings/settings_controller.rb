module Api
  module V1
    module HubSettings
      # Les RÉGLAGES SIMPLES du hub, un geste par écran de `/hub_settings` :
      # langue par défaut, Finances, fiscalité, Google Agenda, écran d'accueil,
      # catégories de messages. `GET /hub_settings` les relit tous d'un coup —
      # un agent n'a pas à ouvrir six écrans pour savoir où en est le hub.
      #
      # Chaque écriture appelle la méthode que l'écran appelle :
      #   locale              → `Hub#update!(default_locale:)` (liste blanche des
      #                          locales livrées, comme `::HubSettings::LocaleController`)
      #   finances            → `::Financio::Settings.update!`
      #   fiscality           → `Hub#update!` (`vat_rates_text`, `mileage_rate_euros`)
      #   google_calendar     → `GoogleCalendarSync.store!`
      #   welcome_screen      → `WelcomeScreen.store!`
      #   message_categories  → `Hub#replace_message_categories!` (PUT, EN BLOC)
      #                          et retour aux cinq d'origine (DELETE)
      class SettingsController < BaseController
        def show
          render json: { hub_settings: settings_json }
        end

        def locale
          valeur = params.require(:default_locale).to_s
          unless I18n.available_locales.map(&:to_s).include?(valeur)
            return render_error("invalid_locale", :unprocessable_content,
                                allowed: I18n.available_locales.map(&:to_s))
          end

          current_hub.update!(default_locale: valeur)
          render json: { hub_settings: settings_json }
        end

        # Seules les clés ENVOYÉES sont touchées : l'écran poste toujours les
        # deux, un client de l'API peut n'en corriger qu'une. Une valeur vide
        # remet le défaut, comme à l'écran (le taux redevient « non fixé »).
        def finances
          attrs = {}
          attrs["safety_months"] = params[:safety_months] if params.key?(:safety_months)
          if params.key?(:reference_hourly_rate_euros)
            attrs["reference_hourly_rate_cents"] =
              ::Financio::Settings.rate_cents_from_euros(params[:reference_hourly_rate_euros])
          end
          return render_error("param_missing", :bad_request, param: "safety_months") if attrs.empty?

          ::Financio::Settings.update!(current_hub, attrs)
          render json: { hub_settings: settings_json }
        rescue ::Financio::Settings::Invalid => e
          render_error(e.code, :unprocessable_content, messages: [ e.message ])
        end

        # Un refus du modèle (taux illisible, taux retiré qu'une pièce porte
        # encore) sort en 422 `invalid` avec ses `messages`, que l'écran montre.
        def fiscality
          current_hub.update!(params.permit(:vat_rates_text, :mileage_rate_euros))
          render json: { hub_settings: settings_json }
        end

        def google_calendar
          GoogleCalendarSync.store!(current_hub, params.fetch(:enabled))
          render json: { hub_settings: settings_json }
        end

        def welcome_screen
          WelcomeScreen.store!(current_hub, params.fetch(:enabled))
          render json: { hub_settings: settings_json }
        end

        # `categories: [{ name, emoji }, …]` — la liste ENTIÈRE, dans l'ordre :
        # elle vaut par son ordre autant que par son contenu. Une ligne sans nom
        # est écartée par le modèle.
        def message_categories
          entrees = Array(params.require(:categories)).map do |c|
            c.respond_to?(:permit) ? c.permit(:name, :emoji) : { name: c.to_s }
          end
          current_hub.replace_message_categories!(entrees)
          render json: { hub_settings: settings_json }
        end

        def reset_message_categories
          current_hub.update!(default_message_categories: [])
          render json: { hub_settings: settings_json }
        end

        private

        def settings_json
          hub = current_hub.reload
          finances = ::Financio::Settings.for(hub)
          {
            hub_id: hub.id,
            default_locale: hub.default_locale,
            available_locales: I18n.available_locales.map(&:to_s),
            vat_rates: hub.vat_rates,
            mileage_rate_euros: hub.mileage_rate_euros,
            finances: {
              safety_months: finances["safety_months"],
              reference_hourly_rate_cents: ::Financio::Settings.reference_hourly_rate_cents(hub)
            },
            # Allumée ≠ branchée : deux questions, deux gestes (cf. GoogleCalendarSync).
            google_calendar_sync: GoogleCalendarSync.enabled?(hub),
            google_calendar_configured: GoogleCalendar::Config.available?,
            welcome_screen: WelcomeScreen.enabled?(hub),
            message_categories: hub.seed_message_categories,
            custom_message_categories: hub.custom_message_categories?
          }
        end
      end
    end
  end
end
