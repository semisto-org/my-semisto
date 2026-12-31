module Api
  module V1
    # v2 (A17) : ce que lisent les écrans React des gestes de masse des Membres,
    # à côté de la liste (`/app/administration/members`) :
    #
    # - `contacts` : les contacts du hub à promouvoir en membres adhérents (v1
    #   `from_contacts`). Leurs adresses ne se lisent que pour qui peut les
    #   promouvoir : un admin du hub. Pour un autre porteur de la lentille, la
    #   coquille seule et `contacts: null` (l'écran le dit), jamais la liste.
    # - `bareme` : le barème des cotisations (v1 `membership_fee_rates#index`),
    #   lisible par la lentille comme en v1 ; ajouter ou retirer une période
    #   reste un geste d'admin (`admin`).
    #
    # Les gestes eux-mêmes passent par l'API existante (`/administratio/members/
    # promote_contacts`, `/administratio/membership_fee_rates`), qui appelle les
    # mêmes méthodes de modèle que la v1, gardée de même.
    class MyAdministrationMembersBulkController < Administratio::BaseController
      include ::Administratio::ScreenV2

      def contacts
        admin = admin_du_hub?
        list = if admin
          Contact.promotable_to_membership(current_hub).order(:organisation_name, :last_name, :first_name)
                 .map { |c| { id: c.id, nom: c.display_name, email: c.email } }
        end
        render json: { administratif_promotion: cadre(nil, requested_fiscal_year).merge(admin: admin, contacts: list,
                                                                                     offerte_jusqu_au: Contact.offered_membership_end.iso8601) }
      end

      def bareme
        admin = admin_du_hub?
        structures = current_hub.structures.ordered.to_a
        default = Structure.default_for(current_hub)
        rows = current_hub.membership_fee_rates.includes(:structure).order(valid_from: :desc, membership_type: :asc).map do |r|
          {
            id: r.id,
            type: { cle: r.membership_type, libelle: ::Administratio::MembersView.type_label(r.membership_type) },
            structure: r.structure&.name,
            montant_cents: r.amount_cents,
            du: r.valid_from.iso8601,
            au: r.valid_until&.iso8601,
            commencee: r.started?
          }
        end
        render json: { administratif_bareme: cadre(nil, requested_fiscal_year).merge(
          admin: admin,
          lignes: rows,
          options: {
            types: ::Administratio::MembersView.options[:types],
            structures: structures.map { |s| { cle: s.id.to_s, libelle: s.name } },
            structure_defaut: default&.id&.to_s
          },
          # La v1 propose une période qui commence au 1er janvier prochain.
          nouvelle: { type: "adherent", du: Date.current.beginning_of_year.next_year.iso8601 }
        ) }
      end

      private

      def admin_du_hub? = Current.user.memberships.find_by(hub_id: current_hub.id)&.admin? || false
    end
  end
end
