import { useEffect, useRef } from 'react'
import * as L from 'leaflet'
import 'leaflet/dist/leaflet.css'

type Props = {
  latitude?: number
  longitude?: number
  radius?: number
  onPick: (latitude: number, longitude: number) => void
}

export default function WorkLocationMap({ latitude, longitude, radius, onPick }: Props) {
  const element = useRef<HTMLDivElement>(null)
  const mapRef = useRef<L.Map | null>(null)
  const overlayRef = useRef<L.LayerGroup | null>(null)

  useEffect(() => {
    if (!element.current) return
    const map = L.map(element.current, { scrollWheelZoom: false }).setView([14.0583, 108.2772], 5)
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
    }).addTo(map)
    mapRef.current = map
    overlayRef.current = L.layerGroup().addTo(map)
    const observer = new ResizeObserver(() => map.invalidateSize({ pan: false }))
    observer.observe(element.current)
    return () => {
      observer.disconnect()
      map.remove()
      mapRef.current = null
      overlayRef.current = null
    }
  }, [])

  useEffect(() => {
    const map = mapRef.current
    if (!map) return
    const pick = (event: L.LeafletMouseEvent) => {
      const point = event.latlng.wrap()
      onPick(Number(point.lat.toFixed(6)), Number(point.lng.toFixed(6)))
    }
    map.on('click', pick)
    return () => { map.off('click', pick) }
  }, [onPick])

  useEffect(() => {
    const map = mapRef.current
    const overlay = overlayRef.current
    if (!map || !overlay) return
    overlay.clearLayers()
    if (typeof latitude !== 'number' || typeof longitude !== 'number' ||
      !Number.isFinite(latitude) || !Number.isFinite(longitude) ||
      Math.abs(latitude) > 85.051129 || Math.abs(longitude) > 180) return

    const point = L.latLng(latitude, longitude)
    if (map.getZoom() < 14) map.setView(point, 14)
    else if (!map.getBounds().contains(point)) map.panTo(point, { animate: false })
    if (typeof radius === 'number' && radius > 0) L.circle(point, { radius, color: '#1677ff' }).addTo(overlay)
    L.circleMarker(point, { radius: 6, color: '#1677ff', fillOpacity: 1 }).addTo(overlay)
  }, [latitude, longitude, radius])

  return <div ref={element} className="work-location-map" aria-label="Bản đồ chọn điểm chấm công" />
}
