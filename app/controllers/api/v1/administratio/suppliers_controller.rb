module Api
  module V1
    module Administratio
      # Administratif › Fournisseurs, en API : le répertoire des contreparties
      # (index), la fiche d'un fournisseur telle que le panneau latéral la montre
      # (show, by_name) et l'édition en ligne d'un champ de sa fiche de
      # facturation (field). Jumeau de `::Administratio::SuppliersController` :
      # même calcul (`AdministratioSupplier`), même lecture dans le hub,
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
        # L'édition en ligne de la v1 (`INLINE_FIELDS`) : l'API ne permet
        # pas plus que la cellule.
        FIELDS = ::Administratio::SuppliersController::INLINE_FIELDS
        # La fiche de facturation, lue comme le panneau la montre.
        CONTACT_FIELDS = ::Administratio::SuppliersController::CONTACT_FIELDS
        RECENT_RECORDS = ::Administratio::SuppliersController::DRAWER_RECORDS

        # GET /administratio/suppliers[?structure_id=&year=&q=&roles[]=&sort=&direction=]
        def index
          sort = params[:sort].presence_in(AdministratioSupplier::SORTS.keys)
          rows = AdministratioSupplier.directory(current_hub, structure: structure, periode: periode,
                                                                    q: params[:q].presence, roles: Array(params[:roles]),
                                                                    tri: sort, direction: (sort && params[:direction] == "asc" ? "asc" : "desc"))
          render json: { suppliers: {
            year: annee, structure_id: structure&.id,
            total_count: rows.size, cap: plafond, capped: rows.size > plafond,
            totals: { expenses_excl_vat_cents: rows.sum(&:depenses_ht), revenues_excl_vat_cents: rows.sum(&:recettes_ht),
                      to_pay_cents: rows.sum(&:a_payer) },
            rows: rows.first(plafond).map { |l| row_json(l) }
          } }
        end

        # GET /administratio/suppliers/:id — un contact du hub.
        def show
          render json: { supplier: record_json(fournisseur(contact: current_hub.contacts.find(params[:id]))) }
        end

        # GET /administratio/suppliers/by-name?name= — un fournisseur tapé ; un
        # nom qui désigne un seul contact du hub rend la fiche de ce contact.
        def by_name
          name = params[:name].to_s.squish
          return render_error("name_required", :unprocessable_content) if name.blank?

          contact = AdministratioSupplier.contact_named(current_hub, name)
          render json: { supplier: record_json(contact ? fournisseur(contact: contact) : fournisseur(nom: name)) }
        end

        # PATCH /administratio/suppliers/:id/field {field, value} — UN champ de
        # la fiche, pris dans la liste blanche de la cellule v1. Même écriture
        # (`update`, donc mêmes validations et même normalisation du n° de TVA).
        # Un contact ne porte pas de date de pièce : aucun exercice ne le
        # verrouille, en v1 non plus.
        def field
          field = params[:field].to_s
          return render_error("field_not_editable", :unprocessable_content, fields: FIELDS) unless FIELDS.include?(field)

          contact = current_hub.contacts.find(params[:id])
          unless contact.update(field => params[:value].to_s.strip.presence)
            return render_error("invalid", :unprocessable_content, field: field, value: params[:value].to_s,
                                                                    messages: contact.errors.full_messages_for(field.to_sym))
          end

          row = AdministratioSupplier.directory(current_hub, structure: structure, periode: periode)
                                          .find { |l| l.contact&.id == contact.id }
          render json: { contact: contact_json(contact), row: row && row_json(row) }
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
          AdministratioSupplier.new(current_hub, contact: contact, nom: nom, structure: structure, annee: annee)
        end

        def row_json(l)
          c = l.contact
          {
            contact_id: c&.id, name: l.nom, role: l.role, records_count: l.nb,
            expenses_excl_vat_cents: l.depenses_ht, expenses_incl_vat_cents: l.expenses_incl_vat, expenses_count: l.expenses_count,
            revenues_excl_vat_cents: l.recettes_ht, revenues_incl_vat_cents: l.revenues_incl_vat, revenues_count: l.revenues_count,
            to_pay_cents: l.a_payer, last_record_on: l.derniere,
            member: l.membre, membership: l.cotisation, membership_until: l.membership_fee_until, semos_cents: l.semos_cents,
            vat_number: c&.vat_number, email: c&.email, city: c&.city
          }
        end

        def record_json(f)
          role = if f.fournisseur? && f.client? then "both" elsif f.client? then "client" else "supplier" end
          {
            contact_id: f.contact&.id, name: f.nom, role: role, year: annee, structure_id: structure&.id,
            first_record_on: f.first_record, last_record_on: f.last_record, years: f.annees,
            expenses_incl_vat_cents: f.expenses_incl_vat, expenses_excl_vat_cents: f.depenses_ht, expenses_count: f.expenses_count,
            revenues_incl_vat_cents: f.revenues_incl_vat, revenues_excl_vat_cents: f.recettes_ht, revenues_count: f.revenues_count,
            to_pay_cents: f.to_pay_cents, to_collect_cents: f.to_collect_cents, missing_receipts_count: f.without_receipt_count,
            contact: f.contact && contact_json(f.contact),
            recent_records: last(f).map do |p|
              expense = p.is_a?(Expense)
              { type: expense ? "expense" : "revenue", id: p.id, date: expense ? p.invoice_date : p.date,
                name: p.name, total_incl_vat_cents: p.total_incl_vat_cents }
            end
          }
        end

        def contact_json(c)
          { id: c.id, kind: c.kind, **CONTACT_FIELDS.index_with { |k| c.public_send(k) } }
        end

        # Les dernières pièces du panneau v1 (`load_drawer`), dépenses et
        # recettes mêlées, la plus récente d'abord.
        def last(f)
          (f.depenses.recent.limit(RECENT_RECORDS).to_a + f.recettes.recent.limit(RECENT_RECORDS).to_a)
            .sort_by { |p| p.is_a?(Expense) ? (p.invoice_date || p.created_at.to_date) : (p.date || p.created_at.to_date) }
            .reverse.first(RECENT_RECORDS)
        end
      end
    end
  end
end
