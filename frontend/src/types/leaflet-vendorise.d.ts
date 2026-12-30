// Leaflet 1.9.4 vendorisé pour la v1 (vendor/javascript/leaflet.js, build ESM),
// importé tel quel par la carte de l'annuaire v2 : une seule copie dans le
// dépôt, aucune dépendance npm de plus. Seule la surface utilisée est typée.
declare module "*/vendor/javascript/leaflet.js" {
  export type LatLngTuple = [number, number];
  export interface Point {
    x: number;
    y: number;
  }
  export interface LatLngBounds {
    readonly _bounds?: never;
  }
  export interface Layer {
    addTo(target: Map | LayerGroup): this;
  }
  export interface Marker extends Layer {
    on(event: string, fn: () => void): this;
    getLatLng(): { lat: number; lng: number };
    setLatLng(at: LatLngTuple): this;
    getElement(): HTMLElement | undefined;
  }
  export interface LayerGroup extends Layer {
    clearLayers(): this;
  }
  export interface Map {
    attributionControl: { setPrefix(prefix: string | false): unknown };
    setView(center: LatLngTuple, zoom: number): this;
    fitBounds(bounds: LatLngBounds, options?: { padding?: [number, number]; paddingTopLeft?: [number, number]; paddingBottomRight?: [number, number]; maxZoom?: number }): this;
    panInside(at: LatLngTuple, options?: { paddingTopLeft?: [number, number]; paddingBottomRight?: [number, number] }): this;
    panTo(center: LatLngTuple): this;
    panBy(offset: [number, number], options?: { animate?: boolean }): this;
    invalidateSize(): this;
    getZoom(): number;
    latLngToLayerPoint(latlng: LatLngTuple): Point;
    on(event: string, fn: () => void): this;
    off(event: string, fn: () => void): this;
    remove(): this;
  }
  export function map(
    el: HTMLElement,
    options?: { zoomControl?: boolean; scrollWheelZoom?: boolean; dragging?: boolean; touchZoom?: boolean; doubleClickZoom?: boolean },
  ): Map;
  export const Browser: { mobile: boolean; touch: boolean };
  export function tileLayer(url: string, options?: { attribution?: string; maxZoom?: number }): Layer;
  export function layerGroup(): LayerGroup;
  export function divIcon(options: { className?: string; html?: string; iconSize?: [number, number]; iconAnchor?: [number, number] }): unknown;
  export function marker(at: LatLngTuple, options?: { icon?: unknown; keyboard?: boolean; title?: string; riseOnHover?: boolean; zIndexOffset?: number; draggable?: boolean; autoPan?: boolean }): Marker;
  export function latLngBounds(points: LatLngTuple[]): LatLngBounds;
  export const control: { zoom(options?: { position?: string; zoomInTitle?: string; zoomOutTitle?: string }): Layer };
}
