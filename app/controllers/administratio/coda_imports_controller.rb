# Administratio — l'IMPORT CODA (audit comptable 2026-10-20, priorité 7) : déposer
# l'extrait de la banque, voir ce qu'il ferait (aperçu, rien d'écrit), importer,
# relire un import et son contrôle de solde, le défaire. Toute la logique vit
# dans `CodaImport` ; l'écran ne fait que la montrer.
class Administratio::CodaImportsController < Administratio::BaseController
  before_action :set_bank_accounts, only: %i[index create]

  def index
    @imports = current_hub.coda_imports.includes(:cash_account, :imported_by).recent.limit(50).to_a
  end

  def show
    @import = current_hub.coda_imports.find(params[:id])
    # Les mouvements créés ET ceux que l'import a reconnus (saisis avant à la main).
    @transactions = @import.cash_account.transactions.where(coda_import_id: @import.id)
                           .or(@import.cash_account.transactions.where(id: @import.adopted_transaction_ids))
                           .includes(:cash_account, :reconciled_document).order(:date, :id).to_a
  end

  # Sans `confirm` : l'aperçu (le contenu du fichier repart dans le formulaire de
  # confirmation). Avec : l'import, tout ou rien.
  def create
    @account = @bank_accounts.find_by(id: params[:cash_account_id])
    @content = params[:content].presence || params[:file]&.read
    @filename = params[:filename].presence || params[:file]&.original_filename
    return redirect_to(administratio_coda_imports_path, alert: t("administratio.coda_imports.err.no_file")) if @account.nil? || @content.blank?

    @content = CodaImport.text_from(@content)
    if params[:confirm].present?
      import = CodaImport.import!(cash_account: @account, text: @content, filename: @filename, user: Current.user)
      redirect_to administratio_coda_import_path(import), notice: t("administratio.coda_imports.created", count: import.created_count)
    else
      @plan = CodaImport.plan(@account, @content)
      render :preview
    end
  rescue CodaImport::Refused => e
    redirect_to administratio_coda_imports_path, alert: e.message
  end

  # Défaire l'import (DELETE) : la trace reste, marquée « défait ».
  def destroy
    import = current_hub.coda_imports.find(params[:id])
    import.undo!
    redirect_to administratio_coda_import_path(import), notice: t("administratio.coda_imports.undone")
  rescue CodaImport::Refused => e
    redirect_to administratio_coda_import_path(import), alert: e.message
  end

  private

  def set_bank_accounts
    @bank_accounts = current_hub.cash_accounts.where(kind: "bank").ordered
  end
end
