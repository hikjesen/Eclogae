import './runtime.js'
import kwAlbum from 'lx/musicSdk/kw/album.js'
import kgAlbum from 'lx/musicSdk/kg/album.js'
import mgAlbum from 'lx/musicSdk/mg/album.js'
import getTxAlbumDetail from './txAlbum.js'
import getWyAlbumDetail from './wyAlbum.js'
import kwSearch from 'lx/musicSdk/kw/musicSearch.js'
import kwComment from 'lx/musicSdk/kw/comment.js'
import kwLyric from 'lx/musicSdk/kw/lyric.js'
import kwPic from 'lx/musicSdk/kw/pic.js'
import kwTipSearch from 'lx/musicSdk/kw/tipSearch.js'
import kwSongList from 'lx/musicSdk/kw/songList.js'
import kgSearch from 'lx/musicSdk/kg/musicSearch.js'
import kgComment from 'lx/musicSdk/kg/comment.js'
import kgLyric from 'lx/musicSdk/kg/lyric.js'
import kgPic from 'lx/musicSdk/kg/pic.js'
import kgSongList from 'lx/musicSdk/kg/songList.js'
import txSearch from 'lx/musicSdk/tx/musicSearch.js'
import txComment from 'lx/musicSdk/tx/comment.js'
import txLyric from 'lx/musicSdk/tx/lyric.js'
import txSongList from 'lx/musicSdk/tx/songList.js'
import searchTxSonglist from './txSonglistSearch.js'
import wySearch from 'lx/musicSdk/wy/musicSearch.js'
import wyComment from 'lx/musicSdk/wy/comment.js'
import wyLyric from 'lx/musicSdk/wy/lyric.js'
import wyMusicInfo from 'lx/musicSdk/wy/musicInfo.js'
import wySongList from 'lx/musicSdk/wy/songList.js'
import mgSearch from 'lx/musicSdk/mg/musicSearch.js'
import mgComment from 'lx/musicSdk/mg/comment.js'
import mgLyric from 'lx/musicSdk/mg/lyric.js'
import mgPic from 'lx/musicSdk/mg/pic.js'
import mgSongList from 'lx/musicSdk/mg/songList.js'
import { handleResponse } from './request.js'

// The QQ and NetEase SDKs define these adapters in their platform index modules.
const txPic = {
  async getPic({ albumId }) {
    return `https://y.gtimg.cn/music/photo_new/T002R500x500M000${albumId}.jpg`
  },
}
const wyPic = {
  getPic({ songmid }) {
    return wyMusicInfo(songmid).promise.then(info => info.al.picUrl)
  },
}
const platforms = new Map([
  ['kw', { musicSearch: kwSearch, lyric: kwLyric, pic: kwPic, songList: kwSongList, comment: kwComment, getAlbumDetail: kwAlbum.getAlbumListDetail.bind(kwAlbum) }],
  ['kg', { musicSearch: kgSearch, lyric: kgLyric, pic: kgPic, songList: kgSongList, comment: kgComment, getAlbumDetail: kgAlbum.getAlbumDetail.bind(kgAlbum) }],
  ['tx', { musicSearch: txSearch, lyric: txLyric, pic: txPic, songList: txSongList, searchSonglist: searchTxSonglist, comment: txComment, getAlbumDetail: getTxAlbumDetail }],
  ['wy', { musicSearch: wySearch, lyric: { getLyric: ({ songmid }) => wyLyric(songmid) }, pic: wyPic, songList: wySongList, comment: wyComment, getAlbumDetail: getWyAlbumDetail }],
  ['mg', { musicSearch: mgSearch, lyric: mgLyric, pic: mgPic, songList: mgSongList, comment: mgComment, getAlbumDetail: mgAlbum.getAlbumDetail.bind(mgAlbum) }],
])

function commentUrl(value) {
  const url = typeof value === 'string' ? value.trim() : ''
  return url.startsWith('//') ? `https:${url}` : url
}

function normalizeComments(list) {
  return list.map(item => ({
    id: String(item.id ?? ''),
    text: String(item.text ?? ''),
    timeStr: String(item.timeStr ?? ''),
    location: String(item.location ?? ''),
    userName: String(item.userName ?? ''),
    avatar: commentUrl(item.avatar),
    likedCount: item.likedCount == null ? null : Number(item.likedCount),
    images: (item.images ?? []).map(commentUrl).filter(Boolean),
    reply: normalizeComments(item.reply ?? []),
  }))
}

async function invoke(method, params) {
  if (method === 'tipSearch') {
    if (typeof params?.keyword !== 'string') throw new Error('tipSearch requires a string keyword')
    const list = await kwTipSearch.search(params.keyword)
    return { list }
  }

  const sdk = platforms.get(params?.source)
  if (!sdk) throw new Error(`Unsupported source: ${params?.source}`)

  switch (method) {
    case 'getComment':
    case 'getHotComment': {
      const { musicInfo, page = 1, limit = 20 } = params
      const result = await sdk.comment[method](musicInfo, page, limit)
      return {
        source: params.source,
        comments: normalizeComments(result.comments),
        total: Number(result.total) || 0,
        page,
        limit,
        maxPage: result.maxPage,
      }
    }
    case 'search': {
      const { keyword } = params
      const page = params.page ?? 1
      const limit = params.limit ?? 30
      if (typeof keyword !== 'string') throw new Error('search requires a string keyword')
      const result = await sdk.musicSearch.search(keyword, page, limit)
      return { list: result.list, total: result.total, page, limit: result.limit, allPage: result.allPage }
    }
    case 'searchSonglist': {
      const { keyword } = params
      const page = params.page ?? 1
      const limit = params.limit ?? 20
      if (typeof keyword !== 'string') throw new Error('searchSonglist requires a string keyword')
      const result = sdk.searchSonglist
        ? await sdk.searchSonglist(keyword, page, limit)
        : await sdk.songList.search(keyword, page, limit)
      return { list: result.list ?? [], total: Number(result.total) || 0, page, limit: Number(result.limit) || limit, source: params.source }
    }
    case 'getSonglistDetail':
    case 'getAlbumDetail': {
      const id = String(params?.id ?? '')
      const page = params.page ?? 1
      if (!id) throw new Error(`${method} requires id`)
      // QQ uses the second argument as its retry counter.
      const result = method === 'getAlbumDetail'
        ? await sdk.getAlbumDetail(id, page)
        : await sdk.songList.getListDetail(id, params.source === 'tx' ? undefined : page)
      return {
        list: result.list ?? [],
        page: Number(result.page) || page,
        limit: Number(result.limit) || (result.list?.length ?? 0),
        total: Number(result.total) || (result.list?.length ?? 0),
        source: params.source,
        info: {
          name: result.info?.name ?? '',
          img: result.info?.img ?? '',
          desc: result.info?.desc ?? '',
          author: result.info?.author ?? '',
          play_count: result.info?.play_count == null ? '' : String(result.info.play_count),
        },
      }
    }
    case 'getLyric': {
      const { lyric, tlyric = '', rlyric = '', lxlyric = '' } = await sdk.lyric.getLyric(params.musicInfo).promise
      if (typeof lyric !== 'string') throw new Error('Get lyric failed')
      return { lyric, tlyric, rlyric, lxlyric }
    }
    case 'getPic': {
      const pic = sdk.pic.getPic(params.musicInfo)
      return { picUrl: await (pic.promise ?? pic) }
    }
    default:
      throw new Error(`Unsupported method: ${method}`)
  }
}

function reply(payload) {
  globalThis.__lx_sdk_call__('rpcResponse', JSON.stringify(payload))
}

globalThis.__lx_sdk_dispatch__ = (action, jsonData) => {
  if (action === 'response') {
    handleResponse(JSON.parse(jsonData))
  } else if (action === 'rpc') {
    const { callId, method, params } = JSON.parse(jsonData)
    invoke(method, params).then(
      result => reply({ callId, ok: true, result }),
      error => reply({ callId, ok: false, error: `${params?.source ?? 'SDK'} ${method}: ${error?.message ?? String(error)}` }),
    )
  }
}
