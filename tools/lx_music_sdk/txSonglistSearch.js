import { signRequest } from 'lx/musicSdk/tx/utils/index.js'
import { dateFormat, decodeName, formatPlayCount } from './utility.js'

export default async function searchTxSonglist(text, page, limit, retryNum = 0) {
  const { statusCode, body } = await signRequest({
    comm: {
      _channelid: '0',
      _os_version: '6.2.9200-2',
      ct: '19',
      cv: '2151',
      guid: '1F70E520B2EAA7D25E11760783C53CA9',
      patch: '118',
      psrf_access_token_expiresAt: 0,
      psrf_qqaccess_token: '',
      psrf_qqopenid: '',
      psrf_qqunionid: '',
      tmeAppID: 'qqmusic',
      tmeLoginType: 0,
      uin: '0',
      wid: '7223299733393904664',
    },
    'music.search.SearchCgiService': {
      module: 'music.search.SearchCgiService',
      method: 'DoSearchForQQMusicDesktop',
      param: {
        grp: 1,
        num_per_page: limit,
        page_num: page,
        query: text,
        remoteplace: 'txt.newclient.playlist',
        search_type: 3,
      },
    },
  })
  const req = body?.['music.search.SearchCgiService'] ?? body?.req
  if (statusCode !== 200 || !req || body?.code != 0 || req.code != 0) {
    if (retryNum >= 3) throw new Error('max retry')
    return searchTxSonglist(text, page, limit, retryNum + 1)
  }
  const rawList = req.data?.body?.songlist?.list ?? []
  const total = Number(req.data?.meta?.sum) || 0
  const list = rawList.map(item => ({
    play_count: formatPlayCount(item.listennum ?? 0),
    id: String(item.dissid),
    author: decodeName(item.creator?.name ?? ''),
    name: decodeName(item.dissname ?? ''),
    time: typeof item.createtime === 'string' && /^\d{4}-\d{2}-\d{2}/.test(item.createtime)
      ? item.createtime.slice(0, 10)
      : item.createtime ? dateFormat(item.createtime, 'Y-M-D') : '',
    img: item.imgurl ?? '',
    total: item.song_count ?? 0,
    desc: decodeName(decodeName(item.introduction ?? '')).replace(/<br\s*\/?>/gi, '\n'),
    source: 'tx',
  }))
  return { list, limit, total, source: 'tx' }
}
