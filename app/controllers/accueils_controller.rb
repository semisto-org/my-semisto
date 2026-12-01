# Refonte, étape 4 — « /home » est la porte d'entrée de la nouvelle interface.
#
# 2026-10-27 (Michael) — l'accueil travail (`/home/work`) est supprimé : « la
# page d'accueil attendue pour un utilisateur actif est Projets ». Qui a un hub
# arrive donc sur Projets ; un membre sans rôle d'équipe, sur l'accueil de My
# Semisto (`Accueil.par_defaut`).
class AccueilsController < ApplicationController
  def show
    if Accueil.par_defaut(Current.user) == "membre"
      redirect_to my_semisto_dashboard_path
    else
      redirect_to root_path
    end
  end
end
