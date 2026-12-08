# Administratio : l'ancienne VUE D'ENSEMBLE v1 (`/administratio/overview`).
# L'accueil d'Administratif est refait en React (`/app/administratif`, API
# `GET /api/v1/my/administratif/accueil`, `Administratio::AccueilVue`) : cette
# adresse, encore dans des signets et des e-mails, y redirige en gardant la
# structure et l'exercice demandés. Les constantes de date servent toujours à
# `AccueilVue`.
class Administratio::OverviewController < Administratio::BaseController
  EXPENSE_DATE = "COALESCE(invoice_date, DATE(created_at))".freeze
  REVENUE_DATE = "COALESCE(date, DATE(created_at))".freeze

  def show
    suite = params.permit(:structure_id, :exercice).to_h.compact_blank
    redirect_to [ "/app/administratif", suite.to_query.presence ].compact.join("?")
  end
end
