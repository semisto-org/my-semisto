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
    class MyAdministratifMembresMasseController < Administratio::BaseController
      include ::Administratio::EcranV2

      def contacts
        admin = admin_du_hub?
        liste = if admin
          Contact.promotable_to_membership(current_hub).order(:organisation_name, :last_name, :first_name)
                 .map { |c| { id: c.id, nom: c.display_name, email: c.email } }
        end
        render json: { administratif_promotion: cadre(nil, exercice_demande).merge(admin: admin, contacts: liste,
                                                                                     offerte_jusqu_au: Contact.fin_adhesion_offerte.iso8601) }
      end

      def bareme
        admin = admin_du_hub?
        structures = current_hub.structures.ordered.to_a
        defaut = Structure.default_for(current_hub)
        lignes = current_hub.membership_fee_rates.includes(:structure).order(valid_from: :desc, membership_type: :asc).map do |r|
          {
            id: r.id,
            type: { cle: r.membership_type, libelle: ::Administratio::MembresVue.libelle_type(r.membership_type) },
            structure: r.structure&.name,
            montant_cents: r.amount_cents,
            du: r.valid_from.iso8601,
            au: r.valid_until&.iso8601,
            commencee: r.started?
          }
        end
        render json: { administratif_bareme: cadre(nil, exercice_demande).merge(
          admin: admin,
          lignes: lignes,
          options: {
            types: ::Administratio::MembresVue.options[:types],
            structures: structures.map { |s| { cle: s.id.to_s, libelle: s.name } },
            structure_defaut: defaut&.id&.to_s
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
