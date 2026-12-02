module Api
  module V1
    module Administratio
      # Administratif › Fournisseurs, en API : le répertoire des contreparties
      # (index), la fiche d'un fournisseur telle que le panneau latéral la montre
      # (show, by_name) et l'édition en ligne d'un champ de sa fiche de
      # facturation (field). Jumeau de `::Administratio::SuppliersController` :
      # même calcul (`AdministratioFournisseur`), même lecture dans le hub,
      # même liste blanche de cellule.
      #
      # « Fournisseur » au sens large : la contrepartie d'une pièce, client
      # compris. Un fournisseur est un CONTACT du hub (`/suppliers/:id`) ou un
      # NOM tapé sur des dépenses (`/suppliers/by-name?name=`) ; un nom qui
      # désigne un seul contact rend la fiche de ce contact.
      class SuppliersController < BaseController
        # Le répertoire se charge en entier (le tableau v2 est sans pagination) ;
        # au-delà de ce plafond, les lignes s'arrêtent et `capped` le dit. Les
        # totaux du pied portent toujours sur tout le jeu filtré.
        CAP = 5_000
        class_attribute :plafond, default: CAP # abaissé par un test, jamais ailleurs
        # L'édition en ligne de la v1 (`CHAMPS_EN_LIGNE`) : l'API ne permet
        # pas plus que la cellule.
        FIELDS = ::Administratio::SuppliersController::CHAMPS_EN_LIGNE
        # La fiche de facturation, lue comme le panneau la montre.
        CONTACT_FIELDS = ::Administratio::SuppliersController::CHAMPS_CONTACT
        RECENT_PIECES = ::Administratio::SuppliersController::PIECES_TIROIR

        # GET /administratio/suppliers[?structure_id=&year=&q=&roles[]=&sort=&direction=]
        def index
          tri = params[:sort].presence_in(AdministratioFournisseur::TRIS.keys)
          lignes = AdministratioFournisseur.repertoire(current_hub, structure: structure, periode: periode,
                                                                    q: params[:q].presence, roles: Array(params[:roles]),
                                                                    tri: tri, sens: (tri && params[:direction] == "asc" ? "asc" : "desc"))
          render json: { suppliers: {
            year: annee, structure_id: structure&.id,
            total_count: lignes.size, cap: plafond, capped: lignes.size > plafond,
            totals: { expenses_excl_vat_cents: lignes.sum(&:depenses_ht), revenues_excl_vat_cents: lignes.sum(&:recettes_ht),
                      to_pay_cents: lignes.sum(&:a_payer) },
            rows: lignes.first(plafond).map { |l| row_json(l) }
          } }
        end

        # GET /administratio/suppliers/:id — un contact du hub.
        def show
          render json: { supplier: fiche_json(fournisseur(contact: current_hub.contacts.find(params[:id]))) }
        end

        # GET /administratio/suppliers/by-name?name= — un fournisseur tapé ; un
        # nom qui désigne un seul contact du hub rend la fiche de ce contact.
        def by_name
          nom = params[:name].to_s.squish
          return render_error("name_required", :unprocessable_content) if nom.blank?

          contact = AdministratioFournisseur.contact_au_nom(current_hub, nom)
          render json: { supplier: fiche_json(contact ? fournisseur(contact: contact) : fournisseur(nom: nom)) }
        end

        # PATCH /administratio/suppliers/:id/field {field, value} — UN champ de
        # la fiche, pris dans la liste blanche de la cellule v1. Même écriture
        # (`update`, donc mêmes validations et même normalisation du n° de TVA).
        # Un contact ne porte pas de date de pièce : aucun exercice ne le
        # verrouille, en v1 non plus.
        def field
          champ = params[:field].to_s
          return render_error("field_not_editable", :unprocessable_content, fields: FIELDS) unless FIELDS.include?(champ)

          contact = current_hub.contacts.find(params[:id])
          unless contact.update(champ => params[:value].to_s.strip.presence)
            return render_error("invalid", :unprocessable_content, field: champ, value: params[:value].to_s,
                                                                    messages: contact.errors.full_messages_for(champ.to_sym))
          end

          ligne = AdministratioFournisseur.repertoire(current_hub, structure: structure, periode: periode)
                                          .find { |l| l.contact&.id == contact.id }
          render json: { contact: contact_json(contact), row: ligne && row_json(ligne) }
        end

        private

        # Une structure d'un autre hub n'existe pas ici (404).
        def structure
          return @structure if defined?(@structure)

          @structure = (current_hub.structures.find(params[:structure_id]) if params[:structure_id].present?)
        end

        # Sans année : toutes les années (le choix « Toutes les années » de la v1).
        def annee
          a = params[:year].to_i
          a if a.between?(2000, 2100)
        end

        def periode = annee && Date.new(annee).all_year

        def fournisseur(contact: nil, nom: nil)
          AdministratioFournisseur.new(current_hub, contact: contact, nom: nom, structure: structure, annee: annee)
        end

        def row_json(l)
          c = l.contact
          {
            contact_id: c&.id, name: l.nom, role: l.role, pieces_count: l.nb,
            expenses_excl_vat_cents: l.depenses_ht, expenses_incl_vat_cents: l.depenses_ttc, expenses_count: l.depenses_nb,
            revenues_excl_vat_cents: l.recettes_ht, revenues_incl_vat_cents: l.recettes_ttc, revenues_count: l.recettes_nb,
            to_pay_cents: l.a_payer, last_piece_on: l.derniere,
            member: l.membre, membership: l.cotisation, membership_until: l.cotisation_jusquau, semos_cents: l.semos_cents,
            vat_number: c&.vat_number, email: c&.email, city: c&.city
          }
        end

        def fiche_json(f)
          role = if f.fournisseur? && f.client? then "les_deux" elsif f.client? then "client" else "fournisseur" end
          {
            contact_id: f.contact&.id, name: f.nom, role: role, year: annee, structure_id: structure&.id,
            first_piece_on: f.premiere_piece, last_piece_on: f.derniere_piece, years: f.annees,
            expenses_incl_vat_cents: f.depenses_ttc, expenses_excl_vat_cents: f.depenses_ht, expenses_count: f.depenses_nb,
            revenues_incl_vat_cents: f.recettes_ttc, revenues_excl_vat_cents: f.recettes_ht, revenues_count: f.recettes_nb,
            to_pay_cents: f.a_payer_cents, to_collect_cents: f.a_encaisser_cents, missing_receipts_count: f.sans_justificatif_nb,
            contact: f.contact && contact_json(f.contact),
            recent_pieces: dernieres(f).map do |p|
              depense = p.is_a?(Expense)
              { type: depense ? "expense" : "revenue", id: p.id, date: depense ? p.invoice_date : p.date,
                name: p.name, total_incl_vat_cents: p.total_incl_vat_cents }
            end
          }
        end

        def contact_json(c)
          { id: c.id, kind: c.kind, **CONTACT_FIELDS.index_with { |k| c.public_send(k) } }
        end

        # Les dernières pièces du panneau v1 (`charger_tiroir`), dépenses et
        # recettes mêlées, la plus récente d'abord.
        def dernieres(f)
          (f.depenses.recent.limit(RECENT_PIECES).to_a + f.recettes.recent.limit(RECENT_PIECES).to_a)
            .sort_by { |p| p.is_a?(Expense) ? (p.invoice_date || p.created_at.to_date) : (p.date || p.created_at.to_date) }
            .reverse.first(RECENT_PIECES)
        end
      end
    end
  end
end
