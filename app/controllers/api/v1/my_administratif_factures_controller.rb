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
    class MyAdministratifFacturesController < Administratio::SalesInvoicesController
      include ::Administratio::EcranV2

      TABLE = "sales_invoices".freeze
      GESTES = %i[create update destroy issue deliver mark_sent unmark_sent refresh_delivery credit_note duplicate champ].freeze
      FICHE = %i[show update destroy issue deliver mark_sent unmark_sent refresh_delivery credit_note duplicate champ].freeze

      # Garde AVANT toute recherche : un jeton n'apprend rien d'une facture.
      skip_before_action :set_invoice
      skip_before_action :drafts_only
      before_action :exiger_ecran!, only: GESTES
      before_action :refuser_prise_d_identite!, only: GESTES
      before_action :set_invoice, only: FICHE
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
          refus_facture(invoice)
        end
      end

      def update
        if @invoice.update(invoice_params)
          render json: SalesInvoiceResource.new(@invoice).serialize
        else
          refus_facture(@invoice)
        end
      end

      # Le tableau : la coquille d'Administratif, les colonnes de la personne,
      # les onglets et leurs comptes, les lignes, les totaux (les notes de
      # crédit se retranchent). La v1 ne filtre ni par structure ni par exercice.
      def index
        base = current_hub.sales_invoices.search(params[:q].presence)
        comptes = base.group(:status).count
        onglet = params[:status].presence_in(SalesInvoice::STATUSES)
        scope = onglet ? base.where(status: onglet) : base
        total = scope.count
        clotures = exercices_clotures
        lignes = scope.recent.includes(:contact, :structure, :revenue, :pole).limit(plafond)
        render json: { administratif_factures: cadre(structure_demandee, exercice_demande).merge(
          colonnes: ::Administratio::DepensesVue.colonnes_json(::Administratio::TableColumns.for(Current.user, TABLE), TABLE),
          lignes: lignes.map { |facture| ligne_json(facture, clotures) },
          filtres: { status: onglet, q: params[:q].presence },
          onglets: [ { cle: nil, libelle: I18n.t("administratio.sales_invoices.tabs.all"), nombre: comptes.values.sum } ] +
                   SalesInvoice::STATUSES.map { |s| { cle: s, libelle: I18n.t("administratio.sales_invoices.tabs.#{s}"), nombre: comptes[s].to_i } },
          total: total, plafond: plafond, tronque: total > plafond,
          totaux: {
            ht_cents: scope.sum(Arel.sql("#{SIGNE} * sales_invoices.amount_excl_vat_cents")).to_i,
            ttc_cents: scope.sum(Arel.sql("#{SIGNE} * sales_invoices.total_incl_vat_cents")).to_i,
            emis_ttc_cents: scope.issued.sum(Arel.sql("#{SIGNE} * sales_invoices.total_incl_vat_cents")).to_i
          },
          aucune: !current_hub.sales_invoices.exists?
        ) }
      end

      # La fiche du tiroir : la facture entière (lignes, ventilation TVA, client,
      # envoi), ses gestes, et les valeurs que le formulaire du brouillon rouvre.
      def show
        corps = SalesInvoiceResource.new(@invoice).to_h.stringify_keys.merge(fiche_json(@invoice, exercices_clotures).stringify_keys)
        render json: { facture: corps.merge("valeurs" => valeurs(@invoice), "acheteur" => acheteur_json(@invoice.contact)) }
      end

      # Ce que le formulaire propose : structures, pôles, taux, mode de prix,
      # et pour un brouillon neuf les valeurs par défaut (`recette` pré-remplit
      # depuis une recette en compta, `dupliquer` depuis une facture).
      def formulaire
        structure = ::Structure.default_for(current_hub)
        brouillon = current_hub.sales_invoices.new(structure: structure)
        if params[:recette].present?
          brouillon.prefill_from(current_hub.revenues.find(params[:recette]))
        elsif params[:dupliquer].present?
          brouillon = current_hub.sales_invoices.where(kind: "invoice").find(params[:dupliquer]).duplicata(Current.user)
        else
          brouillon.lines.build(quantity: 1, vat_rate: current_hub.default_vat_rate)
        end
        render json: { formulaire: {
          structures: current_hub.structures.ordered.map { |s| { cle: s.id.to_s, libelle: s.name } },
          poles: current_hub.poles.where(enabled: true).order(:position).map { |p| { cle: p.id.to_s, libelle: p.label } },
          taux: current_hub.vat_rate_options.map { |r| { cle: r.to_s, libelle: ApplicationController.helpers.vat_rate_label(r) } },
          taux_defaut: current_hub.default_vat_rate.to_s,
          valeurs: valeurs(brouillon),
          acheteur: acheteur_json(brouillon.contact)
        } }
      end

      # Le client d'une facture : ce que sa fiche dit pour la facture (n° de
      # TVA, adresse, e-mail), rechargé à chaque choix. Se corrige par
      # `PATCH /my/administratif/fournisseurs/:id`.
      def acheteur
        render json: { acheteur: acheteur_json(current_hub.contacts.find(params[:id])) }
      end

      # L'objet ou l'échéance d'un BROUILLON, depuis sa cellule (v1 `champ`).
      # Émise, la facture est figée : le serveur refuse.
      def champ
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless CHAMPS_EN_LIGNE.include?(field)
        unless @invoice.draft?
          return render_error("issued_invoice_frozen", :unprocessable_content, field: field,
                              messages: [ I18n.t("administratio.sales_invoices.tableau.figee") ])
        end
        valeur = params[:value].to_s.strip
        if field == "due_date"
          valeur = valeur.presence && (Date.iso8601(valeur) rescue :invalide)
          return render_error("invalid", :unprocessable_content, field: field, messages: [ I18n.t("errors.messages.invalid") ]) if valeur == :invalide
        end
        if @invoice.update(field => valeur)
          render json: { ligne: ligne_json(@invoice.reload, exercices_clotures) }
        else
          propres = @invoice.errors.messages_for(field.to_sym)
          render_error("invalid", :unprocessable_content, field: field, messages: propres.presence || @invoice.errors.full_messages)
        end
      end

      private

      def exiger_ecran! = require_screen!

      # Le refus d'un brouillon : le code nommé, les messages, et `champs` (les
      # erreurs par attribut, ex. `lines.unit_price_euros`) pour que l'écran
      # les rattache au champ fautif.
      def refus_facture(facture)
        render_error(code_invalide(facture), :unprocessable_content, messages: facture.errors.full_messages,
                                                                      champs: facture.errors.to_hash.transform_keys(&:to_s))
      end

      def refuser_prise_d_identite!
        return if performed? || Current.impersonation.nil?
        render_error("impersonation_refused", :forbidden, message: I18n.t("administratio.sales_invoices.impersonation_refused"))
      end

      # Les valeurs que le formulaire du brouillon rouvre (prix saisis en euros
      # à la française, quantités sans zéros inutiles).
      def valeurs(facture)
        {
          title: facture.title.to_s, structure_id: facture.structure_id&.to_s, contact_id: facture.contact_id&.to_s,
          contact: facture.contact&.display_name, pole_id: facture.pole_id&.to_s,
          issue_date: facture.issue_date&.iso8601, due_date: facture.due_date&.iso8601, buyer_reference: facture.buyer_reference.to_s,
          note: facture.note.to_s, prices_include_vat: facture.prices_include_vat? ? true : false,
          revenue_id: facture.revenue_id&.to_s, revenue: facture.revenue&.name,
          lignes: facture.ordered_lines.map do |l|
            { id: l.id, kind: l.kind, description: l.description.to_s, quantity: format_quantite(l.quantity),
              unit_price_euros: l.unit_price_cents.to_i.zero? ? "" : ::Administratio::DepensesVue.saisie(l.unit_price_cents.to_i),
              vat_rate: l.vat_rate.to_s, advance_revenue_id: l.advance_revenue_id&.to_s }
          end
        }
      end

      def format_quantite(valeur)
        return "" if valeur.nil?
        valeur.to_d.to_s("F").sub(/(\.\d*?)0+\z/, '\1').sub(/\.\z/, "").tr(".", ",")
      end

      # La fiche de facturation d'un client : ce qui manque pour émettre.
      def acheteur_json(contact)
        return nil unless contact
        adresse_complete = contact.street.present? && contact.postal_code.present? && contact.city.present?
        {
          id: contact.id, nom: contact.display_name.to_s, vat_number: contact.vat_number.to_s, email: contact.email.to_s,
          street: contact.street.to_s, postal_code: contact.postal_code.to_s, city: contact.city.to_s, country: contact.country.to_s,
          organisation_name: contact.organisation_name.to_s, first_name: contact.first_name.to_s, last_name: contact.last_name.to_s,
          adresse_complete: adresse_complete,
          # Un particulier (sans n° de TVA) peut n'avoir aucune adresse : elle n'est exigée que pour Peppol.
          adresse_requise: contact.vat_number.present?
        }
      end
    end
  end
end
