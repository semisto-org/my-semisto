# ── #1261 (ISC-1312) — LA MESURE UNIQUE DU « NON LU », PINGS COMPRIS ─────────
#
# Trois surfaces disaient trois choses. Le lanceur de l'en-tête et la pastille
# de la barre latérale comptaient les lignes `Notification` ; le bouton Pings de
# la My Bar ne comptait rien du tout. Or un ping ne crée JAMAIS de
# `Notification` — décision d'ISC-66, écrite dans `ping_message.rb` et
# maintenue : une ligne par ping doublerait la section Pings de la barre. Le
# non-lu d'un ping ne vivait donc que sur le jeton de la rangée, c'est-à-dire
# invisible tant qu'on n'ouvrait pas le panneau. Michael, le 2026-09-16 : « les
# pings, en étant "cachés" dans la sidebar repliée, ne facilitent pas la
# visibilité de nouveaux messages. »
#
# Cet objet est LE point de lecture ; les trois surfaces le lisent, aucune ne
# recalcule sa part. Deux composantes, jamais fusionnées à la source — parce que
# l'en-tête s'allume sur le TOTAL (ISC-1313) pendant que la boule de la My Bar
# ne dit que les PINGS (ISC-1314) :
#
#   • `notifications` — `Notification.unread_count_for`, INCHANGÉ par cette
#     issue (elle ne porte pas sa portée : ce compteur n'est pas hub-scopé
#     aujourd'hui, et le rendre tel serait un autre changement, avec ses propres
#     conséquences sur le Builder dont les notifications sont sans hub) ;
#   • `pings` — la somme de `PingConversation.unread_message_counts_for`, donc
#     EXACTEMENT la mesure qui peint les jetons de la rangée : le badge et les
#     jetons ne peuvent pas se contredire, ils sortent du même `GROUP BY`. Nos
#     propres messages n'y comptent pas (la règle est écrite là-bas, pas ici) et
#     la composante est bornée au hub — un ping non lu en Catalunya n'allume
#     rien en Wallonie (ISC-195).
#
# UN SEUL CHEMIN DE MESURE, et c'est `UnreadTally.for(personne, hub)` — en
# requête (`ApplicationController#unread_tally`) comme hors requête (la
# diffusion Turbo, qui n'a ni `Current.user` ni helper de contrôleur). La
# première écriture de cette issue réemployait en requête l'agrégat déjà calculé
# par la barre latérale pour ses jetons, afin d'économiser une requête : c'était
# faux d'un plafond, `sidebar_pings` s'arrêtant aux vingt conversations les plus
# récentes. Au-delà de vingt, le rendu et la diffusion auraient écrit deux
# nombres différents sur le même bouton. `UnreadTally.new` reste public pour les
# `locals` d'un rendu et pour les tests ; rien en production ne l'appelle.
#
# ── #1262 (ISC-1323) — ET UNE TROISIÈME COMPOSANTE : LES SALONS ──────────────
#
# Michael, le 2026-09-16 : « l'important c'est qu'on facilite la transition des
# membres vers Terranova. » Sur Slack, un canal où l'on est passe en gras dès
# qu'une ligne tombe ; ici, une ligne de salon ne prévenait que les ABONNÉS du
# salon (`CampfireLine#notify_room_subscribers`), si bien qu'un membre du projet
# non abonné n'avait rien du tout — ni notification, ni point, ni compteur.
#
# `chats` est la somme de `Campfire.unread_line_counts_for` sur les salons de
# mes projets (ISC-1322) : EXACTEMENT la mesure qui peint le point « nouveau »
# des tuiles Chat, comme `pings` est exactement celle des jetons de la rangée.
# Elle est hub-scopée par construction.
#
# ELLE N'ENTRE PAS DANS LA BOULE DE LA MY BAR, et c'est une décision : cette
# boule est le bouton PINGS, un chat n'est pas un ping. Le lanceur d'en-tête et
# la pastille de la barre, eux, s'allument sur le TOTAL — ce sont les deux
# surfaces qui disent « il y a du nouveau », sans dire de quoi.
class UnreadTally
  attr_reader :notifications, :pings, :chats

  # Hors requête : on ne sait rien, on mesure tout.
  def self.for(user, hub)
    return new if user.nil? || hub.nil?

    new(notifications: Notification.unread_count_for(user, hub),
        pings: PingConversation.total_unread_for(user, hub),
        chats: Campfire.total_unread_for(user, hub))
  end

  def initialize(notifications: 0, pings: 0, chats: 0)
    @notifications = notifications.to_i
    @pings = pings.to_i
    @chats = chats.to_i
  end

  # Ce qui allume le lanceur de l'en-tête et la pastille de la barre (ISC-1313,
  # ISC-1315) : le total, sans distinguer l'origine. Le NOMBRE, lui, ne s'écrit
  # que sur la My Bar — leur pastille d'en-tête n'a jamais porté de chiffre
  # (art. 1150).
  def total = notifications + pings + chats
  def any? = total.positive?

  # Les `locals` des partials — le rendu hors requête ne doit JAMAIS avoir à
  # recalculer quoi que ce soit (#804).
  def to_locals = { notifications: notifications, pings: pings, chats: chats }
end
