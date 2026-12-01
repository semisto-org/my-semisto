class Conceptio::HomeController < InterfaceController
  self.interface_key = "conceptio"

  # Phase 7b.1 — la racine de Conceptio atterrit sur la liste des designs, comme
  # Academio sur ses activités. Le garde de grant hérité d'InterfaceController
  # s'applique AVANT la redirection.
  def index
    redirect_to conceptio_designs_path
  end
end
