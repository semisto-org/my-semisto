module Api
  module V1
    # v2 : les Membres de l'ASBL en React (`/app/administration/members`) : la
    # liste (filtres type et cotisation de la v1, cotisations à régler en pied),
    # la fiche du tiroir, l'édition d'une cellule (date d'adhésion, domicile)
    # et les adresses e-mail d'un membre. Le jumeau de l'écran v1
    # `Administratio::MembersController`.
    #
    # Les gestes de la fiche (changer le type à une date, marquer la
    # cotisation payée, le rappel un par un, le registre) passent par l'API
    # existante `/administratio/members/:id/…`, qui appelle les mêmes méthodes
    # de modèle que la v1 : un changement de type AJOUTE une ligne datée au
    # journal (`MemberEnrollment#change_type!`), il ne réécrit jamais l'histoire.
    #
    # Même garde que la lentille v1 : le scope `administratio` ; `:id` est une
    # adhésion du hub courant (une autre : 404). Comme en v1, ces écrans ne
    # demandent pas d'être admin du hub.
    class MyAdministrationMembersController < Administratio::BaseController
      include ::Administratio::ScreenV2
      include MemberEmailsManagement

      # La liste blanche de la v1 (`MembersController::INLINE_FIELDS`).
      FIELDS = %w[joined_on address].freeze

      before_action :find, except: :index
      # #98 (sécurité) — ajouter une adresse à quelqu'un qui a un compte, c'est
      # pouvoir s'y connecter à sa place (mot de passe oublié, lien magique,
      # « Rendre principale » qui change son identifiant). Les adresses d'un
      # membre : admins du hub, et seulement pour un membre sans compte ; une
      # personne qui a un compte les gère elle-même dans « Mon compte ».
      ADDRESS_ACTIONS = %i[add_address remove_address resend_address main_address].freeze
      before_action :require_api_admin!, only: ADDRESS_ACTIONS
      before_action :keep_personal_account, only: ADDRESS_ACTIONS

      def index
        structure = requested_structure
        view = ::Administratio::MembersView.new(hub: current_hub, user: Current.user, structure: structure,
                                              type: params[:membership_type], membership_fee: params[:fee_status])
        render json: { administration_members: framed(structure, requested_fiscal_year).merge(view.as_json) }
      end

      def show
        render json: { member: record_sheet }
      end

      # UNE cellule (v1 `field`) : la date d'adhésion (ISO) ou le domicile ; un
      # domicile sur plusieurs lignes se corrige dans le registre de la fiche.
      def field
        field = params[:field].to_s
        return refusal(field, "Champ non modifiable") unless FIELDS.include?(field)
        raw = params[:value].to_s.strip
        message =
          if field == "address"
            if @enrollment.member.address.to_s.include?("\n") then I18n.t("administratio.members.tableau.adresse_fiche")
            elsif !@enrollment.member.update(address: raw) then @enrollment.member.errors.full_messages.to_sentence
            end
          else
            date = (raw.presence && Date.iso8601(raw) rescue :invalide)
            if date == :invalide || date.nil? then I18n.t("errors.messages.invalid")
            elsif !@enrollment.update(joined_on: date) then @enrollment.errors.messages_for(:joined_on).to_sentence.presence || @enrollment.errors.full_messages.to_sentence
            end
          end
        return refusal(field, "#{I18n.t("administratio.members.tableau.colonnes.#{field}")} : #{message}") if message
        @enrollment.reload
        account = User.exists?(member_id: @enrollment.member_id)
        render json: { row: ::Administratio::MembersView.row(@enrollment, account) }
      end

      # Les adresses du membre (v1 `edit_emails`) : une secondaire ajoutée reçoit
      # un lien et ne sert qu'une fois confirmée depuis sa boîte.
      def add_address
        address = @enrollment.member.secondary_emails.build(email: params[:email].to_s)
        return render_error("invalid", :unprocessable_content, messages: address.errors.full_messages, fields: { "email" => address.errors.full_messages }) unless address.save
        address.send_confirmation!
        render json: { member: record_sheet }, status: :created
      end

      def remove_address
        find_member_email(@enrollment.member).destroy!
        render json: { member: record_sheet }
      end

      def resend_address
        address = find_member_email(@enrollment.member)
        address.send_confirmation! unless address.confirmed?
        render json: { member: record_sheet }
      end

      def main_address
        address = find_member_email(@enrollment.member)
        return render_error("not_confirmed", :unprocessable_content, messages: [ I18n.t("adresses_secondaires.flash.not_confirmed") ]) unless address.confirmed?
        address.make_primary!
        render json: { member: record_sheet }
      end

      private

      def keep_personal_account
        return unless @enrollment.member.person_managed_addresses?
        render_error("compte_gere_par_la_personne", :unprocessable_content, messages: [ I18n.t("adresses_secondaires.flash.compte_gere_par_la_personne") ])
      end

      def find
        @enrollment = current_hub.member_enrollments.includes(:membership_fees, :membership_type_changes, member: :secondary_emails).find(params[:id])
      end

      def record_sheet = ::Administratio::MemberRecord.new(@enrollment.reload, admin: hub_admin?).as_json

      def hub_admin? = Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? || false

      def refusal(field, message) = render_error("invalid", :unprocessable_content, field: field, messages: [ message ])
    end
  end
end
