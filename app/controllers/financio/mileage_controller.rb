# ISC-1537 → ISC-1541 — « Nos kilomètres ». Les km n'ont pas de structure :
# ils appartiennent aux missions du hub, quelle que soit la structure choisie.
class Financio::MileageController < Financio::BaseController
  PERIODS = %w[ytd last_year rolling].freeze

  def show
    @period = PERIODS.include?(params[:period]) ? params[:period] : "ytd"
    range = Financio::Ledger.new(@scope, period: @period).range
    @mileage = Financio::Mileage.new(@scope, range: range)
  end
end
