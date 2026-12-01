# ISC-1606 (epic #826 phase 6, D39) — « Les Semos » : le tableau de bord du
# groupe de pilotage. Les Semos n'ont pas de structure : il porte sur le hub.
class Financio::SemosController < Financio::BaseController
  def show
    @board = Financio::SemosBoard.new(current_hub)
  end
end
