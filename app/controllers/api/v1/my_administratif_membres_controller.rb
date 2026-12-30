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
    class MyAdministratifMembresController < Administratio::BaseController
      include ::Administratio::EcranV2
      include MemberEmailsManagement

      # La liste blanche de la v1 (`MembersController::CHAMPS_EN_LIGNE`).
      CHAMPS = %w[joined_on address].freeze

      before_action :trouver, except: :index
      # #98 (sécurité) — ajouter une adresse à quelqu'un qui a un compte, c'est
      # pouvoir s'y connecter à sa place (mot de passe oublié, lien magique,
      # « Rendre principale » qui change son identifiant). Les adresses d'un
      # membre : admins du hub, et seulement pour un membre sans compte ; une
      # personne qui a un compte les gère elle-même dans « Mon compte ».
      GESTES_ADRESSES = %i[ajouter_adresse retirer_adresse renvoyer_adresse adresse_principale].freeze
      before_action :require_api_admin!, only: GESTES_ADRESSES
      before_action :garder_compte_personnel, only: GESTES_ADRESSES

      def index
        structure = structure_demandee
        vue = ::Administratio::MembresVue.new(hub: current_hub, user: Current.user, structure: structure,
                                              type: params[:membership_type], cotisation: params[:fee_status])
        render json: { administratif_membres: cadre(structure, exercice_demande).merge(vue.as_json) }
      end

      def show
        render json: { membre: fiche }
      end

      # UNE cellule (v1 `champ`) : la date d'adhésion (ISO) ou le domicile ; un
      # domicile sur plusieurs lignes se corrige dans le registre de la fiche.
      def champ
        field = params[:field].to_s
        return refus(field, "Champ non modifiable") unless CHAMPS.include?(field)
        brut = params[:value].to_s.strip
        message =
          if field == "address"
            if @enrollment.member.address.to_s.include?("\n") then I18n.t("administratio.members.tableau.adresse_fiche")
            elsif !@enrollment.member.update(address: brut) then @enrollment.member.errors.full_messages.to_sentence
            end
          else
            date = (brut.presence && Date.iso8601(brut) rescue :invalide)
            if date == :invalide || date.nil? then I18n.t("errors.messages.invalid")
            elsif !@enrollment.update(joined_on: date) then @enrollment.errors.messages_for(:joined_on).to_sentence.presence || @enrollment.errors.full_messages.to_sentence
            end
          end
        return refus(field, "#{I18n.t("administratio.members.tableau.colonnes.#{field}")} : #{message}") if message
        @enrollment.reload
        compte = User.exists?(member_id: @enrollment.member_id)
        render json: { ligne: ::Administratio::MembresVue.ligne(@enrollment, compte) }
      end

      # Les adresses du membre (v1 `edit_emails`) : une secondaire ajoutée reçoit
      # un lien et ne sert qu'une fois confirmée depuis sa boîte.
      def ajouter_adresse
        adresse = @enrollment.member.secondary_emails.build(email: params[:email].to_s)
        return render_error("invalid", :unprocessable_content, messages: adresse.errors.full_messages, champs: { "email" => adresse.errors.full_messages }) unless adresse.save
        adresse.send_confirmation!
        render json: { membre: fiche }, status: :created
      end

      def retirer_adresse
        find_member_email(@enrollment.member).destroy!
        render json: { membre: fiche }
      end

      def renvoyer_adresse
        adresse = find_member_email(@enrollment.member)
        adresse.send_confirmation! unless adresse.confirmed?
        render json: { membre: fiche }
      end

      def adresse_principale
        adresse = find_member_email(@enrollment.member)
        return render_error("not_confirmed", :unprocessable_content, messages: [ I18n.t("adresses_secondaires.flash.not_confirmed") ]) unless adresse.confirmed?
        adresse.make_primary!
        render json: { membre: fiche }
      end

      private

      def garder_compte_personnel
        return unless @enrollment.member.adresses_gerees_par_la_personne?
        render_error("compte_gere_par_la_personne", :unprocessable_content, messages: [ I18n.t("adresses_secondaires.flash.compte_gere_par_la_personne") ])
      end

      def trouver
        @enrollment = current_hub.member_enrollments.includes(:membership_fees, :membership_type_changes, member: :secondary_emails).find(params[:id])
      end

      def fiche = ::Administratio::MembreFiche.new(@enrollment.reload, admin: admin_du_hub?).as_json

      def admin_du_hub? = Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? || false

      def refus(field, message) = render_error("invalid", :unprocessable_content, field: field, messages: [ message ])
    end
  end
end
