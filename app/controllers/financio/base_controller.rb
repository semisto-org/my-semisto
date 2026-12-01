# ISC-1509 → ISC-1512 — base des écrans de la lentille Finances.
#
# Grant `financio` par hub (le même mécanisme qu'Administratif : un admin
# s'attribue le droit comme tout le monde, c'est visible et auditable). Tout
# passe par un `Financio::Scope` construit ici, sur `current_hub` : aucun écran
# ne touche une pièce autrement, donc aucun ne peut fuir d'un hub à l'autre.
#
# LA STRUCTURE est un paramètre d'URL (ISC-1511) : Semisto ASBL par défaut —
# la structure par défaut du hub —, une autre par son id, ou `all` pour toutes.
# Ce n'est pas un réglage de session : l'écran partagé en visio montre ce qu'on
# a choisi, et un lien envoyé après la réunion le retrouve.
class Financio::BaseController < InterfaceController
  self.interface_key = "financio"

  ALL = "all".freeze

  before_action :set_financio_scope

  helper_method :structure_param

  private

  def set_financio_scope
    @structures = current_hub.structures.ordered.to_a
    requested = params[:structure_id].to_s
    @structure =
      if requested == ALL then nil
      elsif requested.present? then @structures.find { _1.id.to_s == requested } || Structure.default_for(current_hub)
      else Structure.default_for(current_hub)
      end
    @scope = Financio::Scope.new(hub: current_hub, structure: @structure)
    @freshness = Financio::Freshness.new(@scope)
  end

  # Le paramètre à reporter dans chaque lien de la lentille.
  def structure_param = @structure ? @structure.id : ALL
end
