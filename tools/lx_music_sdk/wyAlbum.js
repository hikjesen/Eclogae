import wyMusicDetail from 'lx/musicSdk/wy/musicDetail.js'
import { eapiRequest } from 'lx/musicSdk/wy/utils/index.js'

export default async function getAlbumDetail(id) {
  const { body, statusCode } = await eapiRequest('/api/v1/album/' + id, {}).promise
  if (statusCode !== 200) throw new Error(`HTTP ${statusCode}`)
  if (body.code !== 200) throw new Error(`NetEase album request failed (code ${body.code})`)
  const { album, songs } = body
  const ids = (songs ?? []).map(song => song.id)
  const byId = new Map()
  for (let i = 0; i < ids.length; i += 500) {
    const { list } = await wyMusicDetail.getList(ids.slice(i, i + 500))
    for (const track of list) byId.set(track.songmid, track)
  }
  const list = ids.map(id => byId.get(id)).filter(Boolean)
  return {
    list, page: 1, limit: list.length, total: list.length,
    info: {
      name: album.name, img: album.picUrl, desc: album.description,
      author: album.artist?.name || album.artists?.map(artist => artist.name).join('、'),
    },
  }
}
