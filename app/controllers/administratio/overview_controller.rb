# Administratio : l'ancienne VUE D'ENSEMBLE v1 (`/administratio/overview`).
# L'accueil d'Administratif est refait en React (`/app/administration`, API
# `GET /api/v1/my/administratif/accueil`, `Administratio::AccueilVue`) : cette
# adresse, encore dans des signets et des e-mails, y redirige en gardant la
# structure, l'exercice et la période demandés. Les constantes de date servent toujours à
# `AccueilVue`.
class Administratio::OverviewController < Administratio::BaseController
  EXPENSE_DATE = "COALESCE(invoice_date, DATE(created_at))".freeze
  REVENUE_DATE = "COALESCE(date, DATE(created_at))".freeze

  def show
    suite = params.permit(:structure_id, :exercice).to_h.compact_blank
    # La v1 disait `period`, l'écran React `periode` (`Accueil.tsx`).
    suite["periode"] = params[:period].to_s if params[:period].present?
    redirect_to [ "/app/administration", suite.to_query.presence ].compact.join("?")
  end
end
