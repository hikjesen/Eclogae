import txSongList from 'lx/musicSdk/tx/songList.js'
import { signRequest } from 'lx/musicSdk/tx/utils/index.js'

export default async function getAlbumDetail(albumMid) {
  const { statusCode, body } = await signRequest({
    albumInfo: {
      module: 'music.musichallAlbum.AlbumInfoServer',
      method: 'GetAlbumDetail',
      param: { albumMid },
    },
    albumSongs: {
      module: 'music.musichallAlbum.AlbumSongList',
      method: 'GetAlbumSongList',
      param: { albumMid, begin: 0, num: 500, order: 2 },
    },
  })
  if (statusCode !== 200) throw new Error(`HTTP ${statusCode}`)
  const { code, albumInfo, albumSongs } = body
  if (code !== 0 || albumInfo?.code !== 0 || albumSongs?.code !== 0) {
    throw new Error(`QQ album request failed (code ${code}, albumInfo ${albumInfo?.code}, albumSongs ${albumSongs?.code})`)
  }
  const { basicInfo, singer } = albumInfo.data
  const { songList, totalNum } = albumSongs.data
  const list = txSongList.filterListDetail((songList ?? []).map(item => item.songInfo).filter(Boolean))
  return {
    list, page: 1, limit: 500, total: totalNum ?? list.length,
    info: {
      name: basicInfo.albumName,
      img: basicInfo.picUrl || `https://y.gtimg.cn/music/photo_new/T002R500x500M000${albumMid}.jpg`,
      desc: basicInfo.desc,
      author: singer?.singerList?.map(item => item.singerName ?? item.name).join('、'),
    },
  }
}
