module Api
  module V1
    # v2 : les FACTURES DE VENTE d'Administratif en React
    # (`/app/administration/invoices`) : le tableau « façon Airtable » (colonnes
    # choisies, onglets, recherche, totaux en pied, sans pagination), la fiche
    # du tiroir, l'écriture d'un brouillon (lignes, acompte déduit, client) et
    # tous les gestes de la v1 : émettre, envoyer (Peppol via Recommand, ou
    # e-mail pour un particulier), « Marquer comme envoyée », note de crédit,
    # dupliquer, supprimer un brouillon.
    #
    # Le jumeau de `Administratio::SalesInvoicesController` (v1) : il HÉRITE de
    # l'API `Api::V1::Administratio::SalesInvoicesController`, donc de la même
    # logique (numérotation, TVA, émission, envoi), sans en changer une règle.
    # Une facture émise est immuable : seule une note de crédit la corrige.
    #
    # Les gestes d'argent (écrire, émettre, envoyer, créditer, supprimer) ne
    # passent QUE par l'écran (`require_screen!` : 403 `screen_only` pour un
    # jeton) et sont refusés pendant une prise d'identité (403
    # `impersonation_refused`). Tout se cherche dans `current_hub`.
    class MyAdministrationInvoicesController < Administratio::SalesInvoicesController
      include ::Administratio::ScreenV2

      TABLE = "sales_invoices".freeze
      ACTIONS = %i[create update destroy issue deliver mark_sent unmark_sent refresh_delivery credit_note duplicate champ].freeze
      RECORD = %i[show update destroy issue deliver mark_sent unmark_sent refresh_delivery credit_note duplicate champ].freeze

      # Garde AVANT toute recherche : un jeton n'apprend rien d'une facture.
      skip_before_action :set_invoice
      skip_before_action :drafts_only
      before_action :require_screen_access!, only: ACTIONS
      before_action :refuse_impersonating!, only: ACTIONS
      before_action :set_invoice, only: RECORD
      before_action :drafts_only, only: %i[update destroy]

      # Un brouillon neuf. Depuis une recette (`from_revenue_id`), la recette est
      # rattachée MAIS les lignes viennent du formulaire (déjà pré-remplies par
      # `formulaire?recette=`) : pas de `prefill_from`, sinon chaque ligne
      # serait posée deux fois.
      def create
        invoice = current_hub.sales_invoices.new(created_by: Current.user)
        if (revenue_id = params[:from_revenue_id]).present?
          revenue = current_hub.revenues.find_by(id: revenue_id)
          return render_error("not_found", :not_found, messages: [ "recette introuvable dans ce hub" ]) unless revenue
          invoice.revenue = revenue
        end
        invoice.assign_attributes(invoice_params)
        if invoice.save
          render json: SalesInvoiceResource.new(invoice).serialize, status: :created
        else
          invoice_refusal(invoice)
        end
      end

      def update
        if @invoice.update(invoice_params)
          render json: SalesInvoiceResource.new(@invoice).serialize
        else
          invoice_refusal(@invoice)
        end
      end

      # Le tableau : la coquille d'Administratif, les colonnes de la personne,
      # les onglets et leurs comptes, les lignes, les totaux (les notes de
      # crédit se retranchent). La v1 ne filtre ni par structure ni par exercice.
      def index
        base = current_hub.sales_invoices.search(params[:q].presence)
        accounts = base.group(:status).count
        tab = params[:status].presence_in(SalesInvoice::STATUSES)
        scope = tab ? base.where(status: tab) : base
        total = scope.count
        closings = closed_fiscal_years
        rows = scope.recent.includes(:contact, :structure, :revenue, :pole).limit(plafond)
        render json: { administration_invoices: cadre(requested_structure, requested_fiscal_year).merge(
          colonnes: ::Administratio::ExpensesView.columns_json(::Administratio::TableColumns.for(Current.user, TABLE), TABLE),
          lignes: rows.map { |invoice| row_json(invoice, closings) },
          filtres: { status: tab, q: params[:q].presence },
          onglets: [ { cle: nil, libelle: I18n.t("administratio.sales_invoices.tabs.all"), nombre: accounts.values.sum } ] +
                   SalesInvoice::STATUSES.map { |s| { cle: s, libelle: I18n.t("administratio.sales_invoices.tabs.#{s}"), nombre: accounts[s].to_i } },
          total: total, plafond: plafond, truncated: total > plafond,
          totaux: {
            ht_cents: scope.sum(Arel.sql("#{SIGN} * sales_invoices.amount_excl_vat_cents")).to_i,
            ttc_cents: scope.sum(Arel.sql("#{SIGN} * sales_invoices.total_incl_vat_cents")).to_i,
            issued_ttc_cents: scope.issued.sum(Arel.sql("#{SIGN} * sales_invoices.total_incl_vat_cents")).to_i
          },
          aucune: !current_hub.sales_invoices.exists?
        ) }
      end

      # La fiche du tiroir : la facture entière (lignes, ventilation TVA, client,
      # envoi), ses gestes, et les valeurs que le formulaire du brouillon rouvre.
      def show
        body = SalesInvoiceResource.new(@invoice).to_h.stringify_keys.merge(record_json(@invoice, closed_fiscal_years).stringify_keys)
        render json: { facture: body.merge("valeurs" => valeurs(@invoice), "purchaser" => buyer_json(@invoice.contact)) }
      end

      # Ce que le formulaire propose : structures, pôles, taux, mode de prix,
      # et pour un brouillon neuf les valeurs par défaut (`recette` pré-remplit
      # depuis une recette en compta, `duplicate` depuis une facture).
      def formulaire
        structure = ::Structure.default_for(current_hub)
        draft = current_hub.sales_invoices.new(structure: structure)
        if params[:revenue].present?
          draft.prefill_from(current_hub.revenues.find(params[:revenue]))
        elsif params[:duplicate].present?
          draft = current_hub.sales_invoices.where(kind: "invoice").find(params[:duplicate]).duplicata(Current.user)
        else
          draft.lines.build(quantity: 1, vat_rate: current_hub.default_vat_rate)
        end
        render json: { formulaire: {
          structures: current_hub.structures.ordered.map { |s| { cle: s.id.to_s, libelle: s.name } },
          poles: current_hub.poles.where(enabled: true).order(:position).map { |p| { cle: p.id.to_s, libelle: p.label } },
          rate: current_hub.vat_rate_options.map { |r| { cle: r.to_s, libelle: ApplicationController.helpers.vat_rate_label(r) } },
          default_rate: current_hub.default_vat_rate.to_s,
          valeurs: valeurs(draft),
          purchaser: buyer_json(draft.contact)
        } }
      end

      # Le client d'une facture : ce que sa fiche dit pour la facture (n° de
      # TVA, adresse, e-mail), rechargé à chaque choix. Se corrige par
      # `PATCH /my/administration/suppliers/:id`.
      def purchaser
        render json: { purchaser: buyer_json(current_hub.contacts.find(params[:id])) }
      end

      # L'objet ou l'échéance d'un BROUILLON, depuis sa cellule (v1 `champ`).
      # Émise, la facture est figée : le serveur refuse.
      def champ
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless INLINE_FIELDS.include?(field)
        unless @invoice.draft?
          return render_error("issued_invoice_frozen", :unprocessable_content, field: field,
                              messages: [ I18n.t("administratio.sales_invoices.tableau.figee") ])
        end
        value = params[:value].to_s.strip
        if field == "due_date"
          value = value.presence && (Date.iso8601(value) rescue :invalide)
          return render_error("invalid", :unprocessable_content, field: field, messages: [ I18n.t("errors.messages.invalid") ]) if value == :invalide
        end
        if @invoice.update(field => value)
          render json: { ligne: row_json(@invoice.reload, closed_fiscal_years) }
        else
          own = @invoice.errors.messages_for(field.to_sym)
          render_error("invalid", :unprocessable_content, field: field, messages: own.presence || @invoice.errors.full_messages)
        end
      end

      private

      def require_screen_access! = require_screen!

      # Le refus d'un brouillon : le code nommé, les messages, et `fields` (les
      # erreurs par attribut, ex. `lines.unit_price_euros`) pour que l'écran
      # les rattache au champ fautif.
      def invoice_refusal(invoice)
        render_error(invalid_code(invoice), :unprocessable_content, messages: invoice.errors.full_messages,
                                                                      fields: invoice.errors.to_hash.transform_keys(&:to_s))
      end

      def refuse_impersonating!
        return if performed? || Current.impersonation.nil?
        render_error("impersonation_refused", :forbidden, message: I18n.t("administratio.sales_invoices.impersonation_refused"))
      end

      # Les valeurs que le formulaire du brouillon rouvre (prix saisis en euros
      # à la française, quantités sans zéros inutiles).
      def valeurs(invoice)
        {
          title: invoice.title.to_s, structure_id: invoice.structure_id&.to_s, contact_id: invoice.contact_id&.to_s,
          contact: invoice.contact&.display_name, pole_id: invoice.pole_id&.to_s,
          issue_date: invoice.issue_date&.iso8601, due_date: invoice.due_date&.iso8601, buyer_reference: invoice.buyer_reference.to_s,
          note: invoice.note.to_s, prices_include_vat: invoice.prices_include_vat? ? true : false,
          revenue_id: invoice.revenue_id&.to_s, revenue: invoice.revenue&.name,
          lignes: invoice.ordered_lines.map do |l|
            { id: l.id, kind: l.kind, description: l.description.to_s, quantity: format_quantity(l.quantity),
              unit_price_euros: l.unit_price_cents.to_i.zero? ? "" : ::Administratio::ExpensesView.saisie(l.unit_price_cents.to_i),
              vat_rate: l.vat_rate.to_s, advance_revenue_id: l.advance_revenue_id&.to_s }
          end
        }
      end

      def format_quantity(value)
        return "" if value.nil?
        value.to_d.to_s("F").sub(/(\.\d*?)0+\z/, '\1').sub(/\.\z/, "").tr(".", ",")
      end

      # La fiche de facturation d'un client : ce qui manque pour émettre.
      def buyer_json(contact)
        return nil unless contact
        complete_address = contact.street.present? && contact.postal_code.present? && contact.city.present?
        {
          id: contact.id, nom: contact.display_name.to_s, vat_number: contact.vat_number.to_s, email: contact.email.to_s,
          street: contact.street.to_s, postal_code: contact.postal_code.to_s, city: contact.city.to_s, country: contact.country.to_s,
          organisation_name: contact.organisation_name.to_s, first_name: contact.first_name.to_s, last_name: contact.last_name.to_s,
          complete_address: complete_address,
          # Un particulier (sans n° de TVA) peut n'avoir aucune adresse : elle n'est exigée que pour Peppol.
          address_required: contact.vat_number.present?
        }
      end
    end
  end
end
