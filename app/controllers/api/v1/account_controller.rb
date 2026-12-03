module Api
  module V1
    # « Mon compte » par l'API — le miroir de `::AccountController`. Comme à
    # l'écran, il n'y a pas d'`:id` dans le chemin : le compte est TOUJOURS
    # celui du porteur du jeton, et rien d'autre.
    #
    # Chaque geste écrit les mêmes colonnes, sous les mêmes validations du
    # modèle `User` (langue livrée, format d'heure, teinte de la palette, fuseau
    # connu — un refus est un 422 `invalid`) :
    #   PATCH  /account                    → prénom, nom, fuseau
    #   PATCH  /account/language           → `locale`
    #   PATCH  /account/preferences        → `time_format`
    #   PATCH  /account/notifications      → « Work Can Wait » (#108/#132)
    #   PATCH  /account/daily_digest       → le résumé quotidien, SEUL
    #   PATCH  /account/weekly_tasks_email → l'e-mail du lundi, SEUL
    #   PATCH  /account/away · DELETE      → l'absence (#823)
    #   PATCH  /account/background_tint    → la teinte de fond (#894)
    #   DELETE /account/avatar             → retour aux initiales
    #
    # Ce qui n'est PAS ici, et pourquoi : le mot de passe et les jetons API
    # (des portes d'authentification), le dépôt d'un avatar (un fichier), et
    # l'ADRESSE E-MAIL — la changer par jeton suffirait à prendre le compte,
    # puisque le lien de réinitialisation partirait à la nouvelle adresse. Un
    # jeton volé ne doit pas pouvoir se convertir en compte volé. Ces gestes-là
    # vivent dans `AccountSecurityController`, à l'écran seulement.
    class AccountController < BaseController
      CHEMINS = Rails.application.routes.url_helpers

      before_action { require_scope!(:projecto) }

      # La lecture porte aussi les choix de l'écran v2 « Mon compte », avec
      # leurs libellés (langues, formats d'heure, fuseaux, mois, portée, types
      # de notification, jours) : rien de plus que ce que montre l'écran v1.
      def show
        render json: { account: account_json, choices: choices, timesheet_ratio: timesheet_ratio }
      end

      def update
        return render_error("email_not_settable", :forbidden) if params.key?(:email_address)

        user.update!(params.permit(:first_name, :last_name, :timezone, :birthday_day, :birthday_month))
        render json: { account: account_json }
      end

      def language
        user.update!(locale: params.require(:locale))
        render json: { account: account_json }
      end

      def preferences
        user.update!(time_format: params.require(:time_format))
        render json: { account: account_json }
      end

      # Contrairement au formulaire — qui renvoie TOUTES les cases et recalcule
      # donc tout — l'API ne touche que ce qu'on lui envoie : un client qui
      # coupe les rappels d'échéance ne doit pas, au passage, sourdiner tous les
      # types de notification. Les deux listes gardent la sémantique de l'écran :
      #   notify_kinds      — les types à GARDER ; les autres sont sourdinés
      #   quiet_hours_days  — les jours TRAVAILLÉS (0 = dimanche)
      def notifications
        user.assign_attributes(params.permit(
          :boost_notifications, :web_push_enabled,
          :quiet_hours_enabled, :quiet_hours_start, :quiet_hours_end,
          :notification_scope, :event_reminders, :deadline_reminders, :daily_digest_enabled
        ))
        if params.key?(:notify_kinds)
          kept = Array(params[:notify_kinds]).map(&:to_s)
          user.muted_notification_kinds = User::MUTABLE_NOTIFICATION_KINDS - kept
        end
        if params.key?(:quiet_hours_days)
          user.quiet_hours_days = Array(params[:quiet_hours_days]).map(&:to_i).uniq.sort
        end
        user.save!
        render json: { account: account_json }
      end

      def daily_digest
        user.update!(daily_digest_enabled: boolean(params.fetch(:enabled)))
        render json: { account: account_json }
      end

      def weekly_tasks_email
        user.update!(weekly_tasks_email_enabled: boolean(params.fetch(:enabled)))
        render json: { account: account_json }
      end

      def away
        user.update!(params.permit(:away_from, :away_until, :away_message))
        render json: { account: account_json }
      end

      def clear_away
        user.update!(away_from: nil, away_until: nil, away_message: nil)
        render json: { account: account_json }
      end

      # `""` ou `null` remet la teinte à nil : le retour au fond par défaut,
      # comme le bouton « aucune » de la goutte. Hors palette → 422.
      def background_tint
        user.update!(background_tint: params.fetch(:background_tint).presence)
        render json: { account: account_json }
      end

      def remove_avatar
        user.avatar.purge
        render json: { account: account_json }
      end

      private

      # #747 — le ratio facturé/bénévole du profil v1, sur l'année en cours, en
      # lecture seule : la même requête que l'écran (`Reports::TimesheetQuery`,
      # mêmes droits, heures de démo et projets sans suivi du temps exclus).
      # Hors d'un hub, pas de périmètre où compter : `nil`, comme la v1 qui ne
      # rend pas la section.
      def timesheet_ratio
        return nil if Current.hub.nil?

        today = Time.use_zone(user.timezone.presence || Time.zone) { Date.current }
        from = today.beginning_of_year
        q = Reports::TimesheetQuery.new(user: user, hub: Current.hub, from: from, to: today, person: user, tracked_only: true)
        {
          from: from.iso8601, to: today.iso8601,
          share: q.billable_share,
          total_hours: q.total_hours,
          within_package_hours: q.within_package_hours,
          beyond_package_hours: q.beyond_package_hours,
          volunteer_hours: q.volunteer_hours,
          billable_hours: q.billable_hours,
          # Pas de « 0 € » sur du travail non chiffré : la valorisation n'existe que s'il y a un taux.
          value_cents: q.valued? ? q.billable_value_cents : nil,
          valued_hours: q.valued? ? q.valued_hours : nil
        }
      end

      def user = Current.user

      def boolean(value) = ActiveModel::Type::Boolean.new.cast(value) ? true : false

      def choices
        # L'aperçu à l'heure de la personne (son fuseau), pas à celle de la requête.
        now = user.timezone.present? ? Time.current.in_time_zone(user.timezone) : Time.current
        {
          locales: User::LOCALES.map { |code| { key: code, label: I18n.t("account.locales.#{code}") } },
          time_formats: User::TIME_FORMATS.map do |code|
            { key: code, label: I18n.t("account.time_formats.#{code}"), preview: now.strftime(User.new(time_format: code).time_format_pattern) }
          end,
          timezones: ActiveSupport::TimeZone.all.map { |z| { key: z.name, label: z.to_s } },
          months: (1..12).map { |m| { key: m, label: I18n.t("date.month_names")[m].capitalize } },
          notification_scopes: User::NOTIFICATION_SCOPES.map { |k| { key: k, label: I18n.t("account.notifications.scope.#{k}") } },
          notification_kinds: User::MUTABLE_NOTIFICATION_KINDS.map { |k| { key: k, label: I18n.t("account.notifications.kinds.#{k}") } },
          days: [ 1, 2, 3, 4, 5, 6, 0 ].map { |d| { key: d, label: I18n.t("account.notifications.days.#{d}") } }
        }
      end

      def avatar_url(u)
        return nil unless u.avatar.attached?
        return CHEMINS.rails_blob_path(u.avatar, only_path: true) unless u.avatar.variable?

        CHEMINS.rails_representation_path(u.avatar_variant, only_path: true)
      end

      # La phrase v1 de l'absence : en cours, ou prévue.
      def away_text(u)
        return nil unless u.away_from.present? && u.away_until.present?

        I18n.t(u.away? ? "account.away.current" : "account.away.planned",
               from: I18n.l(u.away_from, format: :long), until: I18n.l(u.away_until, format: :long))
      end

      def account_json
        u = user.reload
        {
          id: u.id, name: u.full_name, first_name: u.first_name, last_name: u.last_name,
          email: u.email_address, timezone: u.timezone, locale: u.locale,
          birthday: (u.birthday? ? { day: u.birthday_day, month: u.birthday_month } : nil),
          # 2026-10-21 — en LECTURE seulement : ajouter une adresse qui ouvre la
          # porte est une porte d'authentification (même raison que l'adresse
          # principale, ci-dessus) ; cela se fait à l'écran, connecté.
          secondary_emails: (u.member&.secondary_emails || []).map { |me| { id: me.id, email: me.email, confirmed: me.confirmed? } },
          available_locales: User::LOCALES,
          time_format: u.time_format, background_tint: u.background_tint,
          background_tints: User::BACKGROUND_TINT_KEYS, avatar: u.avatar.attached?, avatar_url: avatar_url(u),
          away: { from: u.away_from, until: u.away_until, message: u.away_message, text: away_text(u) },
          notifications_silenced: u.notifications_silenced?,
          notifications: {
            boost_notifications: u.boost_notifications, web_push_enabled: u.web_push_enabled,
            notification_scope: u.notification_scope,
            event_reminders: u.event_reminders, deadline_reminders: u.deadline_reminders,
            daily_digest_enabled: u.daily_digest_enabled,
            weekly_tasks_email_enabled: u.weekly_tasks_email_enabled,
            quiet_hours_enabled: u.quiet_hours_enabled,
            quiet_hours_start: u.quiet_hours_start&.strftime("%H:%M"),
            quiet_hours_end: u.quiet_hours_end&.strftime("%H:%M"),
            quiet_hours_days: u.quiet_hours_days,
            muted_kinds: u.muted_notification_kinds,
            mutable_kinds: User::MUTABLE_NOTIFICATION_KINDS
          }
        }
      end
    end
  end
end
