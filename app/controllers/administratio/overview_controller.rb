# Administratio : l'ancienne VUE D'ENSEMBLE v1 (`/administratio/overview`).
# L'accueil d'Administratif est refait en React (`/app/administration`, API
# `GET /api/v1/my/administration/home`, `Administratio::AccueilVue`) : cette
# adresse, encore dans des signets et des e-mails, y redirige en gardant la
# structure, l'exercice et la période demandés. Les constantes de date servent toujours à
# `AccueilVue`.
class Administratio::OverviewController < Administratio::BaseController
  EXPENSE_DATE = "COALESCE(invoice_date, DATE(created_at))".freeze
  REVENUE_DATE = "COALESCE(date, DATE(created_at))".freeze

  def show
    kept = params.permit(:structure_id, :exercice, :fiscal_year, :period).to_h.compact_blank
    suite = LegacyPathRedirect.current_params(kept)
    redirect_to [ "/app/administration", suite.to_query.presence ].compact.join("?")
  end
end
