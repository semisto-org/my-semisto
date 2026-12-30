# Administratio — le TABLEAU DE BORD TRIMESTRIEL TVA : recettes/dépenses du
# trimestre, ventilation par taux, grilles de la déclaration périodique belge et
# contrôles de complétude. Tout le calcul vit dans `VatReturn`.
#
# Priorité 5 (audit comptable 2026-10-20) : le fichier Intervat du trimestre
# (`intervat`), puis le dépôt inscrit (`declare`), son paiement
# (`update_declaration`) et, pour une erreur de saisie, son retrait ; le
# listing annuel des clients assujettis (`listing`).
class Administratio::TvaController < Administratio::BaseController
  before_action :set_vat_return
  before_action :require_hub_admin!, only: %i[declare update_declaration destroy_declaration create_adjustment destroy_adjustment]

  # Onglet des pièces du trimestre (dépenses | recettes | shop), et le filtre
  # « À corriger » (2026-10-21).
  ONGLETS = %w[depenses recettes shop].freeze

  # La page du trimestre est celle de l'écran React (`/app/administration/vat`, API `my/administration/vat`) :
  # grilles, régularisations, pièces corrigées en ligne, dépôt. La garde (lentille, hub courant) et
  # `set_vat_return` ont déjà tranché : la structure (celle du hub, jamais celle d'un autre hub), le trimestre
  # et l'exercice (l'année de la barre, ou « tous ») sont ceux que la v1 AURAIT affichés. Les fichiers
  # (`intervat`, `listing.xml`) et les gestes (POST, PATCH, DELETE) restent servis ici.
  def show
    @onglet = ONGLETS.include?(params[:onglet]) ? params[:onglet] : "depenses"
    @a_corriger = params[:a_corriger] == "1"
    redirige_vers_react(structure_id: @structure&.id, exercice: exercice_annee || Administratio::Exercice::TOUS,
                        quarter: @quarter.key, onglet: (@onglet unless @onglet == "depenses"), a_corriger: (@a_corriger ? "1" : nil))
  end

  def intervat
    export = VatReturnIntervat.new(@vat, restitution: params[:restitution] == "1", payment_form: params[:payment] == "1")
    unless export.ready?
      return redirect_to administratio_tva_path(back_params),
                         alert: export.missing.map { |key| t("administratio.tva.intervat_missing.#{key}", structure: @structure&.name) }.to_sentence
    end
    send_data export.to_xml, filename: export.filename, type: "application/xml", disposition: "attachment"
  end

  # Le listing annuel des clients assujettis (dépôt pour le 31 mars) : l'écran,
  # et son fichier XML pour Intervat (`.xml`).
  def listing
    @years = ClientListing.years_for(current_hub)
    # 2026-10-22 — l'année du listing est celle de l'exercice de la barre ; une
    # année demandée l'emmène avec elle.
    annee = params[:year].presence&.to_i
    aligner_exercice_sur(annee)
    annee ||= (exercice_periode && exercice_annee) || ClientListing.default_year
    @listing = ClientListing.new(current_hub, annee, structure: @structure)
    respond_to do |format|
      # La page est celle de l'écran React (l'année et la structure que la garde a retenues) ;
      # le fichier XML reste servi ici.
      format.html { redirige_vers_react(structure_id: @structure&.id, annee: @listing.year) }
      format.xml do
        unless @listing.ready?
          return redirect_to listing_administratio_tva_path(year: @listing.year, structure_id: @structure&.id),
                             alert: @listing.blockers.map { |key| t("administratio.tva.listing.blockers.#{key}", structure: @structure&.name) }.to_sentence
        end
        send_data @listing.to_xml, filename: @listing.filename, type: "application/xml", disposition: "attachment"
      end
    end
  end

  def declare
    VatDeclaration.file!(@vat, filed_on: declaration_date(:filed_on) || Date.current,
                               restitution: params.dig(:declaration, :restitution) == "1",
                               notes: params.dig(:declaration, :notes))
    redirect_to administratio_tva_path(back_params), notice: t("administratio.tva.filed_flash", quarter: @quarter.label)
  rescue ActiveRecord::RecordInvalid => e
    redirect_to administratio_tva_path(back_params), alert: e.record.errors.full_messages.to_sentence
  end

  def update_declaration
    declaration = @vat.declaration or return redirect_to(administratio_tva_path(back_params))
    if declaration.update(paid_on: declaration_date(:paid_on), notes: params.dig(:declaration, :notes).to_s)
      redirect_to administratio_tva_path(back_params), notice: t("administratio.tva.declaration_saved")
    else
      redirect_to administratio_tva_path(back_params), alert: declaration.errors.full_messages.to_sentence
    end
  end

  def destroy_declaration
    @vat.declaration&.destroy!
    redirect_to administratio_tva_path(back_params), notice: t("administratio.tva.declaration_removed", quarter: @quarter.label)
  end

  # 2026-10-22 — une régularisation du trimestre (grille 61 ou 62), saisie en euros.
  def create_adjustment
    attrs = params.require(:adjustment).permit(:grid, :amount, :reason)
    # MontantSaisi : « 1.234 » n'est pas 1,23 € ; ce qui ne se lit pas est refusé.
    cents = MontantSaisi.cents(attrs[:amount])
    return redirect_to(administratio_tva_path(back_params), alert: t("administratio.tva.adjustments.invalid_amount")) if cents.nil?
    adjustment = current_hub.vat_adjustments.new(
      structure: @structure, year: @quarter.year, quarter: @quarter.number, grid: attrs[:grid],
      amount_cents: cents, reason: attrs[:reason].to_s.strip, created_by: Current.user
    )
    if adjustment.save
      redirect_to administratio_tva_path(back_params), notice: t("administratio.tva.adjustments.created")
    else
      redirect_to administratio_tva_path(back_params), alert: adjustment.errors.full_messages.to_sentence
    end
  end

  def destroy_adjustment
    adjustment = current_hub.vat_adjustments.find(params[:adjustment_id])
    if adjustment.destroy
      redirect_to administratio_tva_path(back_params), notice: t("administratio.tva.adjustments.removed")
    else
      redirect_to administratio_tva_path(back_params), alert: adjustment.errors.full_messages.to_sentence
    end
  end

  private

  def set_vat_return
    @structures = current_hub.structures.ordered
    @structure = @structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
    # 2026-10-22 — les trimestres de l'exercice de la barre. Un trimestre demandé
    # par lien (échéance de l'accueil) emmène l'exercice avec lui.
    demande = VatReturn::Quarter.from_key(params[:quarter])
    aligner_exercice_sur(demande&.year)
    exercice = exercice_periode
    tous = VatReturn.quarters_for(current_hub)
    tous |= [ demande ] if demande
    @quarters = tous.select { |q| exercice.nil? || exercice.cover?(q.range.first) }
    @quarter = demande || [ VatReturn.default_quarter ].find { |q| @quarters.include?(q) } || @quarters.first || VatReturn.default_quarter
    @vat = VatReturn.new(current_hub, @quarter, structure: @structure)
  end

  def back_params = { quarter: @quarter.key, structure_id: @structure&.id }

  def declaration_date(key)
    Date.iso8601(params.dig(:declaration, key).to_s)
  rescue Date::Error
    nil
  end

  def hub_admin? = current_membership&.admin?
  helper_method :hub_admin?

  def require_hub_admin!
    redirect_to administratio_tva_path(back_params), alert: t("flash.tenancy.admins_only") unless hub_admin?
  end
end
