# Refonte, étape 4 — « /home » est la porte d'entrée de la nouvelle interface.
#
# 2026-10-27 (Michael) — l'accueil travail (`/home/work`) est supprimé : « la
# page d'accueil attendue pour un utilisateur actif est Projets ». Qui a un hub
# arrive donc sur Projets ; un membre sans rôle d'équipe, sur l'accueil de My
# Semisto (`Accueil.par_defaut`).
class AccueilsController < ApplicationController
  # 2026-12-02 (Michael) — sur le déploiement v2 (v2.semisto.org), la porte
  # d'entrée est l'accueil React (`/app`). `ACCUEIL_V2=1` l'allume ; sans lui,
  # rien ne change (la v1 garde son accueil).
  def show
    return redirect_to(spa_path(path: nil)) if ENV["ACCUEIL_V2"] == "1"

    if Accueil.par_defaut(Current.user) == "membre"
      redirect_to my_semisto_dashboard_path
    else
      redirect_to root_path
    end
  end
end
