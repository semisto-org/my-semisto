module Api
  module V1
    # Ce que partagent les écrans des carnets de l'Espace Membre (liste et
    # liseuse, propositions, sujets demandés, atelier) : MA fiche membre, tous
    # hubs. Sans fiche membre : 404 `no_member` ; pas membre de l'association :
    # 403 `not_a_member`, sauf en prise d'identité, comme `require_asbl_member!`
    # de la v1. Un jeton doit porter `projecto`.
    #
    # Proposer, envoyer son document, demander un sujet, voter et les gestes de
    # l'atelier se font en son nom propre : refusés en prise d'identité (403
    # `impersonation_refused`), comme la v1.
    module NotebooksApi
      extend ActiveSupport::Concern

      included do
        before_action -> { require_scope!(:projecto) }
        before_action :load_notebooks
      end

      private

      def load_notebooks
        return if performed?
        @notebooks = MemberNotebooks.new(member_actor, impersonation: impersonating?)
        return render_error("no_member", :not_found) if @notebooks.missing_record?
        render_error("not_a_member", :forbidden) unless @notebooks.allowed_member?
      end

      def refuse_impersonation
        return if performed?
        render_error("impersonation_refused", :forbidden, message: I18n.t("carnets.impersonation_refused")) if @notebooks.impersonation?
      end

      # Un `hub_id` reçu : un des hubs associatifs du membre ; à défaut, son seul hub.
      def chosen_hub
        hubs = @notebooks.hubs
        hubs.find_by(id: params[:hub_id]) || (hubs.first if hubs.one?)
      end

      # Les erreurs d'un enregistrement refusé : 422 `invalid`, avec le message par champ.
      def render_invalid(record)
        fields = record.errors.attribute_names.index_with { |a| record.errors.full_messages_for(a).to_sentence }
        render_error("invalid", :unprocessable_content, message: record.errors.full_messages.to_sentence, fields: fields)
      end
    end
  end
end
