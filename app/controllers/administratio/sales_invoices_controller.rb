# Administratio — les FACTURES DE VENTE (2026-10-27, Billit → Recommand.eu).
# Brouillon (écrire, corriger, supprimer) puis émission (numéro, PDF, recette).
# Hub-scopé : tout passe par `current_hub.sales_invoices`.
#
# 2026-11-01 (Michael) — la liste est un tableau « façon Airtable » : colonnes
# choisies par personne, sans pagination, totaux en pied ; l'objet et l'échéance
# d'un BROUILLON s'éditent en ligne (`champ`). Une facture s'ouvre dans le
# panneau latéral (`show` dans la frame) et un brouillon s'y modifie
# (Administratio::DrawerEditing). Émise, elle est figée : une note de crédit la corrige.
class Administratio::SalesInvoicesController < Administratio::BaseController
  include Administratio::DrawerEditing

  TABS = %w[draft issued].freeze
  CHAMPS_EN_LIGNE = %w[title due_date].freeze
  # Le montant signé : une note de crédit se retranche.
  SIGNE = "CASE WHEN sales_invoices.kind = 'credit_note' THEN -1 ELSE 1 END"

  before_action :set_invoice, only: %i[show edit update destroy issue pdf deliver mark_sent unmark_sent refresh_delivery credit_note champ]
  before_action :drafts_only, only: %i[edit update destroy]
  before_action :set_referentials, only: %i[new create edit update]

  def index
    @tab = params[:status].presence_in(TABS)
    @query = params[:q].presence
    @piece = current_hub.sales_invoices.find_by(id: params[:piece]) if params[:piece].present?
    # La liste est l'écran React (`/app/administratif/factures`) : mêmes onglets, même recherche, même facture
    # ouverte dans le tiroir. L'onglet est un onglet connu, la facture une facture du hub.
    return if redirige_vers_react(status: @tab, q: @query, piece: @piece&.id)

    base = current_hub.sales_invoices.search(@query)
    @counts = base.group(:status).count
    @count_all = @counts.values.sum
    scope = @tab ? base.where(status: @tab) : base
    # Les notes de crédit se retranchent.
    @total_cents = scope.issued.sum(Arel.sql("CASE WHEN sales_invoices.kind = 'credit_note' THEN -total_incl_vat_cents ELSE total_incl_vat_cents END"))
    # 2026-11-01 — plus de pagination : toutes les factures du filtre, totaux en pied.
    @total_count = scope.count
    @footer_ht = scope.sum(Arel.sql("#{SIGNE} * sales_invoices.amount_excl_vat_cents"))
    @footer_ttc = scope.sum(Arel.sql("#{SIGNE} * sales_invoices.total_incl_vat_cents"))
    @invoices = scope.recent.includes(:contact, :structure, :revenue, :pole)
  end

  # 2026-12-01 : les acomptes qu'on peut déduire pour ce client (JSON pour le
  # formulaire) : chaque recette, avec ses lignes d'acompte prêtes à poser.
  def advances
    except = current_hub.sales_invoices.find_by(id: params[:invoice_id])&.revenue_id
    incl = ActiveModel::Type::Boolean.new.cast(params[:prices_include_vat])
    candidats = SalesInvoice.advance_candidates(current_hub, params[:contact_id], except_revenue_id: except)
    restes = SalesInvoice.advance_remaining(candidats)
    list = candidats.map do |revenue|
      { id: revenue.id, name: revenue.name, date: (l(revenue.date) if revenue.date),
        total: helpers.eur_cents(revenue.total_incl_vat_cents),
        lines: SalesInvoice.advance_lines_for(revenue, prices_include_vat: incl, restes: restes).map { _1.merge(unit_price: format("%.2f", _1[:unit_price_cents] / 100.0).tr(".", ",")) } }
    end
    render json: { advances: list }
  end

  # L'objet ou l'échéance d'un brouillon, depuis sa cellule. Émise, la facture
  # est figée (la cellule le dit, et le serveur refuse).
  def champ
    field = params[:field].to_s
    return head :unprocessable_entity unless CHAMPS_EN_LIGNE.include?(field)
    erreur = nil
    if !@invoice.draft?
      erreur = { field: field, message: t("administratio.sales_invoices.tableau.figee"), valeur: params[:value] }
    else
      valeur = params[:value].to_s.strip
      valeur = (valeur.presence && Date.iso8601(valeur) rescue :invalide) if field == "due_date"
      if valeur == :invalide || !@invoice.update(field => valeur)
        message = valeur == :invalide ? t("errors.messages.invalid") : @invoice.errors.messages_for(field.to_sym).to_sentence.presence || @invoice.errors.full_messages.to_sentence
        erreur = { field: field, message: "#{t("administratio.sales_invoices.tableau.colonnes.#{field}")} : #{message}", valeur: params[:value] }
        @invoice.reload
      end
    end
    flux = [ turbo_stream.replace(helpers.dom_id(@invoice, :rangee), partial: "rangee",
                                  locals: { invoice: @invoice, courante: params[:courante].present?, enregistre: (field unless erreur), erreur: erreur }) ]
    flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) unless erreur
    render turbo_stream: flux, status: (erreur ? :unprocessable_entity : :ok)
  end

  # La fiche d'une facture est le tiroir React (`?piece=<id>`) ; le panneau (Turbo Frame) reste servi. Son PDF,
  # son envoi (Peppol, courriel), « Marquer comme envoyée » et les autres gestes (POST) restent servis ici.
  def show
    redirige_vers_react(id: @invoice.id) unless turbo_frame_request?
  end

  def new
    # 2026-11-27, « Dupliquer » : brouillon neuf pré-rempli depuis une facture (jamais une note de crédit).
    @source = current_hub.sales_invoices.where(kind: "invoice").find(params[:duplicate]) if params[:duplicate].present?
    revenue = current_hub.revenues.find(params[:revenue_id]) if @source.nil? && params[:revenue_id].present?
    # Le brouillon neuf est le tiroir `?piece=nouvelle` de la liste React, dupliqué ou prérempli depuis la
    # facture ou la recette du hub que les `find` ci-dessus viennent de retrouver (404 sinon).
    return if !turbo_frame_request? && redirige_vers_react(dupliquer: @source&.id, recette: revenue&.id)

    if @source
      @invoice = @source.duplicata(Current.user)
    else
      @invoice = current_hub.sales_invoices.new(structure: Structure.default_for(current_hub))
      if revenue
        @invoice.prefill_from(revenue)
      else
        @invoice.lines.build(quantity: 1, vat_rate: current_hub.default_vat_rate)
      end
    end
  end

  def create
    @invoice = current_hub.sales_invoices.new(invoice_params)
    @invoice.created_by = Current.user
    if @invoice.save
      redirect_to administratio_sales_invoice_path(@invoice), notice: t("administratio.sales_invoices.flash.created")
    else
      render :new, status: :unprocessable_content
    end
  end

  # « Modifier » (un brouillon : `drafts_only` renvoie une facture émise à sa fiche) est le formulaire du tiroir
  # React (`?piece=<id>&mode=modifier`) ; le panneau (Turbo Frame) reste servi.
  def edit
    redirige_vers_react(id: @invoice.id) unless turbo_frame_request?
  end

  def update
    if @invoice.update(invoice_params)
      return render_drawer_saved(@invoice, "administratio/sales_invoices/show") if drawer_request?
      redirect_to administratio_sales_invoice_path(@invoice), notice: t("administratio.sales_invoices.flash.updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @invoice.destroy!
    redirect_to administratio_sales_invoices_path, notice: t("administratio.sales_invoices.flash.destroyed")
  end

  # « Émettre la facture » — le seul geste qui prend un numéro.
  def issue
    @invoice.issue!(Current.user)
    redirect_to administratio_sales_invoice_path(@invoice),
                notice: t("administratio.sales_invoices.flash.#{@invoice.credit_note? ? "issued_credit_note" : "issued"}", number: @invoice.reference)
  rescue SalesInvoice::NotIssuable => e
    redirect_to administratio_sales_invoice_path(@invoice),
                alert: t("administratio.sales_invoices.flash.not_issuable", reasons: e.reasons.to_sentence)
  rescue ActiveRecord::RecordInvalid => e
    # La recette ou la facture refusée en cours d'émission (verrou d'exercice
    # posé entre-temps…) : tout est annulé, le numéro n'est pas pris.
    redirect_to administratio_sales_invoice_path(@invoice),
                alert: t("administratio.sales_invoices.flash.not_issuable", reasons: e.record.errors.full_messages.to_sentence)
  end

  # « Créer une note de crédit » — un brouillon qui reprend la facture émise.
  def credit_note
    note = @invoice.build_credit_note(Current.user)
    note.save!
    redirect_to edit_administratio_sales_invoice_path(note), notice: t("administratio.sales_invoices.flash.credit_note_created")
  rescue ArgumentError, ActiveRecord::RecordInvalid
    redirect_to administratio_sales_invoice_path(@invoice), alert: t("administratio.sales_invoices.flash.frozen")
  end

  # « Envoyer au client » — Peppol si le client y est inscrit, email sinon.
  def deliver
    SalesInvoiceDelivery.new(@invoice).deliver!(Current.user)
    redirect_to administratio_sales_invoice_path(@invoice),
                notice: t("administratio.sales_invoices.delivery.flash.sent_#{@invoice.delivery_channel}", address: @invoice.delivery_address)
  rescue SalesInvoiceDelivery::NotSendable => e
    redirect_to administratio_sales_invoice_path(@invoice),
                alert: t("administratio.sales_invoices.delivery.flash.not_sendable", reasons: e.reasons.to_sentence)
  rescue RecommandClient::Error => e
    redirect_to administratio_sales_invoice_path(@invoice),
                alert: t("administratio.sales_invoices.delivery.flash.failed", message: [ *e.details ].presence&.to_sentence || e.message)
  rescue SalesInvoiceDelivery::EmailFailed => e
    redirect_to administratio_sales_invoice_path(@invoice),
                alert: t("administratio.sales_invoices.delivery.flash.email_failed", message: e.message)
  end

  # 2026-11-27 — « Marquer comme envoyée » : envoyée au client hors My Semisto.
  def mark_sent
    SalesInvoiceDelivery.new(@invoice).mark_sent_manually!(Current.user, on: params[:sent_on].presence || Date.current)
    redirect_to administratio_sales_invoice_path(@invoice),
                notice: t("administratio.sales_invoices.delivery.flash.marked_sent", date: l(@invoice.sent_at.to_date, format: :long))
  rescue SalesInvoiceDelivery::NotSendable => e
    redirect_to administratio_sales_invoice_path(@invoice), alert: e.reasons.to_sentence
  rescue SalesInvoiceDelivery::InvalidManualDate
    redirect_to administratio_sales_invoice_path(@invoice), alert: t("administratio.sales_invoices.delivery.flash.invalid_date")
  end

  def unmark_sent
    SalesInvoiceDelivery.new(@invoice).unmark_sent_manually!
    redirect_to administratio_sales_invoice_path(@invoice), notice: t("administratio.sales_invoices.delivery.flash.unmarked_sent")
  rescue SalesInvoiceDelivery::NotSendable => e
    redirect_to administratio_sales_invoice_path(@invoice), alert: e.reasons.to_sentence
  end

  def refresh_delivery
    SalesInvoiceDelivery.new(@invoice).refresh!
    redirect_to administratio_sales_invoice_path(@invoice), notice: t("administratio.sales_invoices.delivery.flash.refreshed")
  rescue RecommandClient::Error, ArgumentError => e
    redirect_to administratio_sales_invoice_path(@invoice), alert: t("administratio.sales_invoices.delivery.flash.failed", message: e.message)
  end

  # Le PDF : celui de l'émission (fichier figé), ou un aperçu calculé du brouillon.
  def pdf
    if @invoice.issued? && @invoice.pdf.attached?
      send_data @invoice.pdf.download, filename: @invoice.pdf_filename, type: "application/pdf", disposition: "inline"
    else
      send_data SalesInvoicePdf.new(@invoice).render, filename: @invoice.pdf_filename, type: "application/pdf", disposition: "inline"
    end
  end

  private

  def rangee_locals(invoice) = { invoice: invoice }

  def set_invoice
    @invoice = current_hub.sales_invoices.find(params[:id])
  end

  def drafts_only
    return if @invoice.draft?
    redirect_to administratio_sales_invoice_path(@invoice), alert: t("administratio.sales_invoices.flash.frozen")
  end

  def set_referentials
    @structures = current_hub.structures.ordered
    @poles = current_hub.poles.where(enabled: true).order(:position)
    @contacts = current_hub.contacts.order(:organisation_name, :last_name, :first_name)
  end

  def invoice_params
    permitted = params.require(:sales_invoice).permit(
      :title, :structure_id, :contact_id, :pole_id, :revenue_id, :issue_date, :due_date, :buyer_reference, :note, :prices_include_vat,
      lines_attributes: %i[id kind description quantity unit_price_euros vat_rate position advance_revenue_id _destroy]
    )
    # Une recette d'un AUTRE hub ne se rattache pas (ISC-204).
    if permitted[:revenue_id].present? && !current_hub.revenues.exists?(id: permitted[:revenue_id])
      permitted.delete(:revenue_id)
    end
    permitted
  end
end
