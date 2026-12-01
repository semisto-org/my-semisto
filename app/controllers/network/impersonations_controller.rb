# ISC-239/240 (#131) — point d'entrée superadmin de l'impersonation, dans /network.
#
# Hérite de InterfaceController (interface_key = "network") : la garde superadmin
# est donc appliquée à `index` et `create`. Un non-superadmin ne peut JAMAIS
# atteindre ces actions (test négatif). La SORTIE, elle, vit hors de cette garde
# (ImpersonationsController racine) pour rester joignable par l'utilisateur
# impersoné depuis n'importe quelle page.
#
# ISC-1231→1234 (#1241) — LA CIBLE N'EST PLUS UN ADMIN DE HUB, C'EST N'IMPORTE QUI.
#
# Décision de Michael du 2026-09-15 : « En tant que superadmin, je dois pouvoir
# faire une impersonation de n'importe quel utilisateur ». Le périmètre
# provisoire de #130 (« jamais un simple membre ») est RENVERSÉ : la personne qui
# signale un problème est presque toujours un membre ordinaire, et c'est
# précisément son écran qu'on a besoin de voir. Le garde « admin du hub »
# disparaît ; trois refus subsistent, et ils sont chacun prouvés par un test :
# pas soi-même, pas un compte non humain (Nova, comptes IA — un chatbot n'est
# même pas un `User`), pas de cible sans adhésion dans le hub choisi. Le
# quatrième, l'empilement (#892), vit dans le concern `Authentication` parce que
# c'est le seul passage obligé.
class Network::ImpersonationsController < InterfaceController
  self.interface_key = "network"

  # ISC-1232 — la liste plate est morte : tous les membres de tous les hubs ne
  # tiennent pas à l'écran. On CHERCHE, et on borne ce qu'on rend.
  RESULTATS_MAX = 50

  # Journal + recherche de la personne dont on veut voir l'écran.
  def index
    @open_sessions = ImpersonationSession.open.recent.includes(:superadmin, :target_user, :hub)
    @past_sessions = ImpersonationSession.closed.recent.includes(:superadmin, :target_user, :hub).limit(50)
    @stale_ids = ImpersonationSession.stale.pluck(:id).to_set

    @query = params[:q].to_s.strip
    trouves = @query.present? ? rechercher(@query) : []
    # Une ligne de plus que le plafond : c'est ce qui permet de DIRE que la
    # recherche déborde, au lieu de rendre 50 lignes en laissant croire au compte.
    @tronque = trouves.size > RESULTATS_MAX
    @resultats = trouves.first(RESULTATS_MAX)
  end

  # Démarre l'impersonation d'un utilisateur dans un hub où il a une adhésion.
  def create
    target = User.find(params[:user_id])
    hub = Hub.find(params[:hub_id])

    if target.id == Current.user.id
      redirect_to network_impersonations_path, alert: t("network.impersonation.not_self") and return
    end
    # Nova et les comptes IA ne sont l'écran de personne. (Un chatbot n'est pas un
    # `User` du tout : `Chatbot` est un modèle à part, sans session ni identité.)
    unless target.human?
      redirect_to network_impersonations_path, alert: t("network.impersonation.not_human") and return
    end
    # L'adhésion au hub choisi reste la frontière : le rôle ne compte plus, le
    # LIEN si. Sans elle, on fabriquerait une session dans un hub où la personne
    # n'a rien à voir — une fuite inter-hubs par la porte de l'impersonation.
    unless hub.memberships.exists?(user_id: target.id)
      redirect_to network_impersonations_path, alert: t("network.impersonation.not_member") and return
    end

    # #892 — refus explicite plutôt qu'une trace : le concern lève, on le traduit.
    imp = begin
      start_impersonation!(target, hub)
    rescue Authentication::ImpersonationEmpilee
      redirect_to root_path, alert: t("network.impersonation.already_impersonating") and return
    end
    redirect_to root_path, notice: t("network.impersonation.started", name: imp.target_user.display_name)
  end

  private

  # Une ligne par (personne, hub) : la même personne peut être membre de
  # plusieurs hubs, et l'écran qu'on veut voir est celui d'UN hub précis. Le
  # motif est cherché sur le nom composé ET l'e-mail par le scope du modèle
  # (`User.nom_ou_email_like`, #1063) — jamais une seconde écriture du SQL.
  def rechercher(motif)
    Membership.joins(:user, :hub)
      .where(users: { kind: "human" })
      .where.not(user_id: Current.user.id)
      .merge(User.nom_ou_email_like("%#{motif}%"))
      .order("users.first_name", "users.last_name", "hubs.name")
      .limit(RESULTATS_MAX + 1)
      .preload(:user, :hub)
      .to_a
  end
end
