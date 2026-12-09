module Api
  module V1
    # Ce que partagent les gestes de coordination des missions des Food Forest
    # Heroes dans l'Espace Membre (créer et corriger une mission, accepter ou
    # décliner une idée, l'équipe) : MA fiche membre, tous mes hubs. Comme la v1
    # (`require_asbl_member!`) : sans fiche, 404 `no_member` ; une fiche qui
    # n'adhère pas à l'association, 403 `not_a_member` (sauf en prise
    # d'identité, qui lit comme le membre). Un jeton doit porter `projecto`.
    #
    # Tous ces gestes sont refusés en prise d'identité (403
    # `impersonation_refused`), comme la v1 : un admin qui emprunte une identité
    # n'écrit rien « en son nom ». Seule la lecture de la note d'engagement passe.
    module MyMissionsAccess
      extend ActiveSupport::Concern

      included do
        before_action -> { require_scope!(:projecto) }
        before_action :load_missions
      end

      private

      def impersonation? = Current.impersonation.present?

      def load_missions
        return if performed?
        member = Current.user.member
        return render_error("no_member", :not_found) unless member
        return render_error("not_a_member", :forbidden) unless impersonation? || member.asbl_member?
        @missions = MissionsMembre.new(member, impersonation: impersonation?)
      end

      def refuse_impersonation!
        return if performed? || !impersonation?
        render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused"))
      end

      # Les gestes d'admin : un admin d'un hub de la personne. Pour tout autre,
      # la mission (ou la page) n'existe pas, comme la v1 (`head :not_found`).
      def require_admin!
        return if performed?
        render_not_found unless @missions.admin?
      end

      def render_refused(record)
        fields = record.errors.attribute_names.index_with { |a| record.errors.full_messages_for(a).to_sentence }
        render_error("invalid", :unprocessable_content, message: record.errors.full_messages.to_sentence, fields: fields)
      end

      def person(member) = member && { id: member.id, name: member.display_name }
    end
  end
end
