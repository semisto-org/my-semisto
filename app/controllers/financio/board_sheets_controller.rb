# « Fiche pour le CA »: the first screen of Chiffres, on one A4 page. Same right,
# same structure and same fiscal year as the screen it is downloaded from.
class Financio::BoardSheetsController < Financio::BaseController
  def show
    page = Financio::OverviewPage.new(hub: current_hub, structure_id: params[:structure_id], year: params[:year])
    return redirect_to("/app/finances?#{{ structure_id: structure_param }.to_query}") if page.scope.empty?

    sheet = Financio::BoardSheetPdf.new(page)
    send_data sheet.render, filename: sheet.filename, type: "application/pdf", disposition: "attachment"
  end
end
