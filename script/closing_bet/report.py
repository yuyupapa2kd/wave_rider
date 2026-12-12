#!/usr/bin/env python3
"""Deterministic reports. Market collection uses the existing Rails Kiwoom client."""
import argparse
import datetime as dt
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import re
import tempfile
from urllib.parse import quote, urlparse
from zoneinfo import ZoneInfo

KST = ZoneInfo('Asia/Seoul')
ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / 'storage/closing_bet'
VAULT = Path('/Users/yuyupapa/Library/Mobile Documents/iCloud~md~obsidian/Documents/yuyupapa/주식투자_국장')
VERSION = 'closing-bet-v1'
os.environ.setdefault('MPLCONFIGDIR', str(ROOT / 'tmp/closing-bet-matplotlib'))


def read(path):
    return json.loads(Path(path).read_text())


def atomic(path, content):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', dir=path.parent, delete=False) as f:
        f.write(content)
        f.flush()
        os.fsync(f.fileno())
        tmp = f.name
    os.replace(tmp, path)


def save(path, data):
    atomic(path, json.dumps(data, ensure_ascii=False, indent=2))


def number(value):
    s = str(value).replace(',', '').strip()
    if not s:
        raise ValueError('숫자 자료 누락')
    n = abs(float(s))
    if not math.isfinite(n):
        raise ValueError('유효하지 않은 숫자')
    return n


def timestamp(text):
    return dt.datetime.strptime(text, '%Y%m%d%H%M%S').replace(tzinfo=KST)


def minute_bars(rows, cutoff, divisor=1):
    """Use completed 1-minute bars only. KRX closing print at 15:30 is explicit."""
    result = {}
    for r in rows:
        t = timestamp(r['cntr_tm'])
        clock = t.strftime('%H%M%S')
        if not ('090000' <= clock < '152000' or clock == '153000'):
            continue
        end = t if clock == '153000' else t + dt.timedelta(minutes=1)
        if end > cutoff:
            continue
        b = dict(time=t, end=end, open=number(r['open_pric']) / divisor,
                 high=number(r['high_pric']) / divisor, low=number(r['low_pric']) / divisor,
                 close=number(r['cur_prc']) / divisor, volume=number(r['trde_qty']))
        if min(b[k] for k in ('open', 'high', 'low', 'close')) <= 0:
            raise ValueError('0 이하 가격')
        if b['low'] > min(b['open'], b['close']) or b['high'] < max(b['open'], b['close']):
            raise ValueError('OHLC 범위 불일치')
        result[t] = b
    total, qty, date = 0, 0, None
    for t, b in sorted(result.items()):
        if t.date() != date:
            total, qty, date = 0, 0, t.date()
        total += (b['high'] + b['low'] + b['close']) / 3 * b['volume']
        qty += b['volume']
        b['vwap'] = total / qty if qty else None
        b['approx_value'] = total
    return list(sorted(result.values(), key=lambda b: b['time']))


def three_minute(bars):
    groups = {}
    for b in bars:
        t = b['time'].replace(minute=b['time'].minute // 3 * 3, second=0)
        if t not in groups:
            groups[t] = dict(b, time=t)
        else:
            g = groups[t]
            g.update(high=max(g['high'], b['high']), low=min(g['low'], b['low']),
                     close=b['close'], volume=g['volume'] + b['volume'], vwap=b['vwap'], end=b['end'])
    return list(groups.values())


def metrics(stock, packet):
    cutoff = dt.datetime.fromisoformat(packet['cutoff'])
    bars = minute_bars(stock.get('bars', []), cutoff)
    dates = [dt.date.fromisoformat(d) for d in packet['trading_dates'][-3:]]
    bars = [b for b in bars if b['time'].date() in dates]
    day = [b for b in bars if b['time'].date() == cutoff.date()]
    if not day or len({b['time'].date() for b in bars}) < 3:
        raise ValueError('3거래일 자료 부족')
    if (cutoff - day[-1]['end']).total_seconds() > 180 and not packet.get('preview'):
        raise ValueError('기준 시각의 최신 분봉 누락')
    if any(min(b['time'].hour * 60 + b['time'].minute for b in bars if b['time'].date() == d) > 9 * 60 + 2 for d in dates):
        raise ValueError('장 시작 자료 부족: VWAP 계산 불가')
    last, high, low = day[-1], max(b['high'] for b in day), min(b['low'] for b in day)
    prev = number(stock['meta']['lastPrice'])
    if prev <= 0 or not last['vwap']:
        raise ValueError('전일 종가 또는 VWAP 누락')
    position = (last['close'] - low) / (high - low) if high > low else None
    past = [b for b in bars if b['time'].date() < cutoff.date() and b['time'].strftime('%H:%M') <= day[-1]['time'].strftime('%H:%M')]
    sums = [sum((b['high'] + b['low'] + b['close']) / 3 * b['volume'] for b in past if b['time'].date() == d) for d in dates[:-1]]
    prior = sum(sums) / len(sums) if sums and all(v > 0 for v in sums) else None
    rate = (last['close'] / prev - 1) * 100
    index_code = '001' if stock['meta']['marketCode'] == '0' else '101'
    index_rows = next((x['bars'] for x in packet.get('indices', []) if x['code'] == index_code), [])
    ib = minute_bars(index_rows, cutoff, 100)
    iprev = [b for b in ib if b['time'].date() < cutoff.date()]
    itoday = [b for b in ib if b['time'].date() == cutoff.date()]
    market_rate = (itoday[-1]['close'] / iprev[-1]['close'] - 1) * 100 if iprev and itoday else None
    spread = (last['close'] / last['vwap'] - 1) * 100
    passes = position is not None and position >= .75 and last['close'] > last['vwap'] and rate > 0 and market_rate is not None and rate > market_rate and last['close'] >= day[0]['open']
    return dict(ticker=stock['ticker'], name=stock['meta']['name'], sector=stock['meta']['upName'],
                market=stock['meta']['marketName'], price=last['close'], vwap=last['vwap'],
                price_position=position, change_rate=rate, market_rate=market_rate,
                intraday_rate=(last['close'] / day[0]['open'] - 1) * 100,
                vwap_distance=spread, relative_rate=rate - market_rate if market_rate is not None else None,
                value_ratio_2d=last['approx_value'] / prior if prior else None,
                trade_value=number(stock['rank']['trde_prica']) * 1e6,
                technical_pass=passes, last_bar=last['end'].isoformat(),
                high=high, low=low, bars=bars)


def context(packet):
    result = dict(version=VERSION, cutoff=packet['cutoff'], status=packet['status'],
                  ranking_received_at=packet.get('ranking_received_at'), preview=packet.get('preview'),
                  warning='VWAP는 1분봉 HLC3×거래량 근사, 매일 KRX 개장 시 초기화. 거래활성도는 전 2일 대비이며 20일 지표가 아님.',
                  errors=packet.get('errors', []), candidates=[], rejected=[])
    for stock in packet.get('stocks', []):
        try:
            m = metrics(stock, packet)
            m.pop('bars')
            result['candidates'].append(m)
        except (ValueError, KeyError) as e:
            result['rejected'].append(dict(ticker=stock['ticker'], reason=str(e)))
    result['candidates'].sort(key=lambda c: (not c['technical_pass'], -c['trade_value']))
    return result


def chart(bars, path, title, subtitle, show_vwap=True):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    from matplotlib import font_manager
    from matplotlib.patches import Rectangle
    font = Path('/System/Library/Fonts/AppleSDGothicNeo.ttc')
    if font.exists():
        font_manager.fontManager.addfont(str(font))
        plt.rcParams['font.family'] = font_manager.FontProperties(fname=str(font)).get_name()
    plt.rcParams['axes.unicode_minus'] = False
    if not bars:
        raise ValueError('빈 차트 생성 금지')
    fig, (ax, vol) = plt.subplots(2, 1, figsize=(15, 6.5), gridspec_kw={'height_ratios': [4, 1]}, sharex=True)
    fig.patch.set_facecolor('#f8fafc')
    boundaries = []
    for i, b in enumerate(bars):
        color = '#dc4048' if b['close'] >= b['open'] else '#3475cb'
        ax.vlines(i, b['low'], b['high'], color=color, linewidth=.7)
        ax.add_patch(Rectangle((i - .33, min(b['open'], b['close'])), .66,
                              max(abs(b['close'] - b['open']), b['close'] * .00002), facecolor=color, edgecolor=color))
        vol.bar(i, b['volume'], width=.7, color=color)
        if i == 0 or b['time'].date() != bars[i - 1]['time'].date():
            boundaries.append(i)
            if i:
                ax.axvline(i - .5, color='#94a3b8', linestyle='--', linewidth=.7)
    if show_vwap:
        for date in dict.fromkeys(b['time'].date() for b in bars):
            xs = [i for i, b in enumerate(bars) if b['time'].date() == date]
            ax.plot(xs, [bars[i]['vwap'] for i in xs], color='#db9814', linewidth=1.5,
                    label='일별 근사 VWAP' if date == bars[0]['time'].date() else None)
        ax.legend(loc='upper left', fontsize=9)
    ticks = sorted(set(boundaries + [len(bars) - 1]))
    vol.set_xticks(ticks, [bars[i]['time'].strftime('%m/%d\n%H:%M') for i in ticks])
    ax.set_title(title + '\n' + subtitle, loc='left', fontsize=12, pad=14)
    vol.set_ylabel('거래량')
    for a in (ax, vol):
        a.grid(axis='y', alpha=.15)
        a.spines[['top', 'right']].set_visible(False)
        a.ticklabel_format(axis='y', style='plain', useOffset=False)
    ax.set_xlim(-1, len(bars))
    fig.tight_layout()
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(path, dpi=145)
    plt.close(fig)


def pct(n):
    return f'{n:+.2f}%' if n is not None else '자료 없음'


def validate_analysis(packet, analysis):
    cutoff = dt.datetime.fromisoformat(packet['cutoff'])
    if '<!-- closing-bet:' in json.dumps(analysis, ensure_ascii=False):
        raise ValueError('분석에 문서 제어 마커를 포함할 수 없음')
    urls = set()
    for source in analysis.get('sources', []):
        url = source['url']
        if urlparse(url).scheme not in ('https', 'http'):
            raise ValueError('출처 URL 오류')
        published = dt.datetime.fromisoformat(source['published_at'])
        if published.tzinfo is None or published > cutoff:
            raise ValueError('공개 시각 누락 또는 미래 정보')
        urls.add(url)
    candidates = analysis.get('candidates', [])
    if len(candidates) > 10 or len({c['ticker'] for c in candidates}) != len(candidates):
        raise ValueError('후보 중복 또는 10개 초과')
    eligible = {c['ticker']: c for c in context(packet)['candidates'] if c['technical_pass']}
    for c in candidates:
        if c['ticker'] not in eligible:
            raise ValueError('기술적 필수 조건 미충족 후보')
        if not c.get('source_urls') or not set(c['source_urls']).issubset(urls):
            raise ValueError('후보의 재료 출처가 검증되지 않음')
        for field in ('thesis', 'risk'):
            if not c.get(field):
                raise ValueError(f'후보 {field} 누락')
    if not analysis.get('market_summary') or not analysis.get('flow_summary'):
        raise ValueError('시장/자금 흐름 분석 누락')
    return candidates


def market_section(packet, assetdir, relative):
    cutoff = dt.datetime.fromisoformat(packet['cutoff'])
    out = []
    for market in packet.get('market_quotes', []):
        q = market['data']
        name = '코스피' if market['code'] == '001' else '코스닥'
        out.append(f"{name}: 거래대금 {number(q['trde_prica']) / 100:,.1f}억원 · 상승 {q.get('rising', '?')} / 하락 {q.get('fall', '?')}종목 · 실제 수신 {market['received_at']} (기준 시각 직후 순차 조회)")
    for x in packet.get('indices', []):
        name = '코스피' if x['code'] == '001' else '코스닥'
        bars = minute_bars(x['bars'], cutoff, 100)
        dates = set(dt.date.fromisoformat(d) for d in packet['trading_dates'][-3:])
        bars = [b for b in bars if b['time'].date() in dates]
        filename = f"{x['code']}-initial.png"
        chart(three_minute(bars), assetdir / filename, name, 'KRX · 3분봉 · ' + packet['cutoff'], False)
        out.append(f'![{name}]({relative}/{filename})')
    for x in packet.get('us_indices', []):
        data, bars = x['data'], []
        q = data['indicators']['quote'][0]
        eastern = ZoneInfo('America/New_York')
        for i, ts in enumerate(data.get('timestamp', [])):
            time = dt.datetime.fromtimestamp(ts, eastern)
            close_time = time.replace(hour=16, minute=0, second=0)
            if close_time > cutoff or any(q[k][i] is None for k in ('open', 'high', 'low', 'close', 'volume')):
                continue
            bars.append(dict(time=time, open=q['open'][i], high=q['high'][i], low=q['low'][i], close=q['close'][i], volume=q['volume'][i]))
        if not bars:
            continue
        filename = ('sp500' if x['symbol'] == '^GSPC' else 'nasdaq') + '-initial.png'
        chart(bars, assetdir / filename, x['name'], '미국 완료된 정규장 일봉 · Yahoo 제공 거래량 (거래대금 아님)', False)
        out.extend([f"직전 미국 정규장 {bars[-1]['time'].date()}: {x['name']} {bars[-1]['close']:,.2f}", f"![{x['name']}]({relative}/{filename})"])
    return '\n\n'.join(out)


def render_initial(packet, analysis, destination):
    selected = validate_analysis(packet, analysis)
    date = dt.date.fromisoformat(packet['trade_date'])
    filename = 'trading-' + date.strftime('%y-%m-%d') + '.md'
    relative = 'assets/' + date.isoformat()
    assetdir = destination / relative
    ctx = context(packet)
    by_ticker = {s['ticker']: s for s in packet['stocks']}
    complete = dt.datetime.now(KST).isoformat(timespec='seconds')
    out = [f'---\ntrade_date: {date}\nstrategy_version: {VERSION}\ndata_cutoff: "{packet["cutoff"]}"\ncreated_at: "{complete}"\npreview: {str(packet.get("preview", False)).lower()}\n---',
           f'# {date} 종가베팅 보고서',
           '**검증용 미리보기 — 실제 14:30 추천 보고서가 아닙니다.**' if packet.get('preview') else '**14:30 기준 조건부 매매 계획 · 당일 실시간 갱신 없음**',
           f"순위: 키움 통합(KRX+NXT), 수신 {packet.get('ranking_received_at', '미확인')}. 차트·가격·성과: KRX 정규장.",
           '## 시장 분위기', analysis['market_summary'], market_section(packet, assetdir, relative),
           '## 자금 흐름과 주요 이슈', analysis['flow_summary'],
           '거래대금 집중은 순자금 유입과 다릅니다. 아래 업종 통계는 선정 전 100종목 범위의 통합 거래대금이며 시장 전체 업종 통계가 아닙니다.',
           '| 업종 | 종목 수 | 통합 거래대금(억원) |\n|---|---:|---:|']
    sectors = {}
    for s in packet['stocks']:
        name = s['meta'].get('upName') or '미분류'
        count, value = sectors.get(name, (0, 0))
        sectors[name] = (count + 1, value + number(s['rank']['trde_prica']) * 1e6)
    out += [f'| {name} | {count} | {value / 1e8:,.1f} |' for name, (count, value) in sorted(sectors.items(), key=lambda x: -x[1][1])[:10]]
    out += ['## 종가베팅 후보', ctx['warning'], '제시된 수치는 검증 중인 전략 가설이며 실제 매수 전 MTS에서 가격·시장조치를 다시 확인합니다.']
    if not selected:
        out.append('**조건 충족 후보 없음.** ' + analysis.get('no_candidates_reason', '재료·기술적 조건을 함께 충족하는 후보를 확인하지 못했습니다.'))
    for i, c in enumerate(selected, 1):
        s = by_ticker[c['ticker']]
        m = metrics(s, packet)
        filename_png = c['ticker'] + '-initial.png'
        chart(three_minute(m['bars']), assetdir / filename_png, f"{i}. {m['name']} ({c['ticker']})", 'KRX · 3분봉 · ' + packet['cutoff'])
        out += [f"### {i}. {m['name']} ({c['ticker']})", c['thesis'],
                f"- 기준가격 {m['price']:,.0f}원 · 일별 근사 VWAP {m['vwap']:,.0f}원 · VWAP 이격 {pct(m['vwap_distance'])}",
                f"- 전일 대비 {pct(m['change_rate'])} · 시가 대비 {pct(m['intraday_rate'])} · 시장 대비 {pct(m['relative_rate'])}",
                f"- 당일 고저 범위 위치 {m['price_position']:.1%} · 통합 거래대금 {m['trade_value'] / 1e8:,.1f}억원",
                '- **15:10~15:19 조건:** 당시 KRX VWAP 위에서 완료된 3분봉 2개가 유지되고 마지막 봉의 저가가 직전보다 낮아지지 않을 때만 검토.',
                f"- **마감 전 가격 상한:** 위 조건 확인 시점 가격 × 1.003 이하. 현재 기준 관찰 구간은 {m['vwap']:,.0f}~{m['high']:,.0f}원이며 고정 매수 주문 가격이 아닙니다.",
                '- **15:20~15:30 단일가 조건:** 예상체결가가 당시 VWAP 이상이며 15:19 기준가격 × 1.005 이하일 때만 검토. 지정가를 유효 호가 단위로 내림하고 미체결 허용.',
                '- **무효화:** VWAP 이탈·업종 약세 전환·VI 또는 시세 지연·상한가격 초과. 두 진입 방식은 대안이며 자동 분할 매수 지시가 아닙니다.',
                '- **위험:** ' + c['risk'],
                '\n'.join(f'- [재료 출처]({url})' for url in c['source_urls']),
                f"![{m['name']} 3거래일 차트]({relative}/{filename_png})",
                f"<!-- closing-bet:review:{c['ticker']}:start -->\n*다음 거래일 14:00 기준 복기 대기*\n<!-- closing-bet:review:{c['ticker']}:end -->"]
    out += ['## 출처와 데이터 품질', f"검토 {len(packet['stocks'])}종목 · 분봉 지표 계산 가능 {len(ctx['candidates'])}종목 · 기술적 조건 통과 {sum(c['technical_pass'] for c in ctx['candidates'])}종목."]
    out += [f"- [{s['title']}]({s['url']}) — 공개 {s['published_at']}" for s in analysis.get('sources', [])]
    out += ['- ' + e for e in packet.get('errors', [])]
    out += ['- ' + r['ticker'] + ': ' + r['reason'] for r in ctx['rejected']]
    out += ['- 20일 동일 시각 거래대금, 장중 수급 확정 여부, 이벤트 일정 등 미확보 항목은 확인되지 않은 정보이며 통과로 간주하지 않습니다.',
            '## 수동 매매일지\n<!-- closing-bet:manual -->',
            '| 항목 | 직접 입력 |\n|---|---|\n| 실제 거래 종목 | |\n| 매수 시각·가격·수량 | |\n| 매도 시각·가격·수량 | |\n| 수수료·세금 | |\n| 실현손익 | |\n| 선택 이유 | |\n| 조건 준수 여부 | |\n| 느낀 점·개선점 | |']
    manifest = dict(version=VERSION, report_date=date.isoformat(), filename=filename,
                    candidates=[by_ticker[c['ticker']] | {'bars': [], 'analysis': c} for c in selected])
    return filename, '\n\n'.join(out) + '\n', manifest


def update_reviews(original, replacements):
    if '<!-- closing-bet:manual -->' not in original:
        raise ValueError('수동 일지 영역 누락')
    head, manual = original.split('<!-- closing-bet:manual -->', 1)
    for ticker, value in replacements.items():
        start = f'<!-- closing-bet:review:{ticker}:start -->'
        end = f'<!-- closing-bet:review:{ticker}:end -->'
        if head.count(start) != 1 or head.count(end) != 1:
            raise ValueError('복기 영역 중복 또는 누락')
        before, remaining = head.split(start, 1)
        _, after = remaining.split(end, 1)
        head = before + start + '\n' + value + '\n' + end + after
    return head + '<!-- closing-bet:manual -->' + manual


def review_content(stock, packet, assetdir, relative):
    cutoff = dt.datetime.fromisoformat(packet['cutoff'])
    bars = minute_bars(stock.get('bars', []), cutoff)
    prior_date = dt.date.fromisoformat(packet['report_date'])
    prev = [b for b in bars if b['time'].date() == prior_date]
    today = [b for b in bars if b['time'].date() == cutoff.date()]
    if not prev or not today or (cutoff - today[-1]['end']).total_seconds() > 180:
        return '**복기 자료 부족 — 수익률을 계산하지 않았습니다.**'
    closes = [b for b in prev if b['time'].strftime('%H:%M') == '15:30']
    if not closes:
        return '**전일 KRX 종가 체결 자료 없음 — 종가 대비 수익률 계산 보류.**'
    base = closes[-1]['close']
    change = lambda p: (p / base - 1) * 100
    image_name = stock['ticker'] + '-review-' + cutoff.date().isoformat() + '.png'
    dates = set(dt.date.fromisoformat(d) for d in packet['trading_dates'][-3:])
    chart(three_minute([b for b in bars if b['time'].date() in dates]), assetdir / image_name,
          stock['meta']['name'] + ' 다음 거래일 복기', 'KRX · ' + packet['cutoff'])
    three = three_minute(prev)
    signals = []
    for left, right in zip(three, three[1:]):
        if '15:10' <= right['end'].strftime('%H:%M') <= '15:19' and left['vwap'] and right['vwap'] and left['close'] > left['vwap'] and right['close'] > right['vwap'] and right['low'] >= left['low']:
            signals.append(right['end'].strftime('%H:%M'))
    signal = ', '.join(signals) if signals else '확인되지 않음'
    return '\n\n'.join([f"#### 다음 거래일 움직임 — {cutoff.date()} 14:00 기준",
        f"전일 KRX 종가 {base:,.0f}원 · 시가 갭 {pct(change(today[0]['open']))} · 고가 {pct(change(max(b['high'] for b in today)))} · 저가 {pct(change(min(b['low'] for b in today)))} · 기준 시각 가격 {pct(change(today[-1]['close']))}",
        f"자료 종료: {today[-1]['end'].isoformat()}. 수익률은 전일 종가 대비 가격 변화이며 실제 거래손익이 아닙니다.",
        f"전일 마감 전 가격·VWAP 조건 확인 시각: {signal}. 업종·호가·VI 및 실제 체결까지 충족했는지는 확인되지 않았습니다. 단일가 예상체결 시계열 미확보 시 단일가 조건은 판단 불가입니다.",
        f"![다음 거래일 차트]({relative}/{image_name})"])


def publish(packet_path, analysis_path, destination):
    packet = read(packet_path)
    if packet['status'] not in ('ready', 'partial'):
        raise ValueError('게시 가능한 수집 상태가 아님')
    if packet.get('preview') and destination.resolve() == VAULT.resolve():
        raise ValueError('미리보기는 실제 Obsidian 보고서 폴더에 게시할 수 없음')
    destination.mkdir(parents=True, exist_ok=True)
    state_dir = Path(packet_path).parent
    with (state_dir / 'publish.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if packet['mode'] == 'initial':
            if (state_dir / 'published.json').exists():
                return read(state_dir / 'published.json')
            filename, content, manifest = render_initial(packet, read(analysis_path), destination)
            path = destination / filename
            if path.exists():
                raise ValueError('기존 보고서 보호: 덮어쓰기하지 않습니다')
            # Exclusive creation: concurrent user creation is never overwritten.
            with path.open('x', encoding='utf-8') as f:
                f.write(content)
                f.flush()
                os.fsync(f.fileno())
            manifest.update(path=str(path), sha256=hashlib.sha256(content.encode()).hexdigest(), notification='pending')
            save(state_dir / 'published.json', manifest)
            return manifest
        path = destination / ('trading-' + dt.date.fromisoformat(packet['report_date']).strftime('%y-%m-%d') + '.md')
        if not path.exists():
            raise ValueError('복기할 원본 문서 없음')
        event = state_dir / 'review-published.json'
        if event.exists():
            return read(event)
        original = path.read_text()
        relative = 'assets/' + packet['report_date']
        replacements = {s['ticker']: review_content(s, packet, destination / relative, relative) for s in packet['stocks']}
        review_analysis = read(analysis_path) if analysis_path else {}
        for ticker, text in review_analysis.get('reviews', {}).items():
            if ticker not in replacements:
                raise ValueError('원본에 없는 후보 복기')
            replacements[ticker] += '\n\n**예상과 실제:** ' + text
        updated = update_reviews(original, replacements)
        if path.read_text() != original:
            raise ValueError('사용자가 문서를 편집 중입니다. 새 내용 확인 후 재실행하세요.')
        backup = state_dir / 'before-review.md'
        if not backup.exists():
            atomic(backup, original)
        atomic(path, updated)
        manifest = dict(path=str(path), filename=path.name, report_date=packet['report_date'], notification='pending', candidates=packet['universe'])
        save(event, manifest)
        return manifest


def slack_target():
    """알림 대상(Slack 워크스페이스·사용자 ID)은 개인 식별 정보라 저장소가 아닌 환경 변수나 프로젝트 .env에서 읽는다."""
    values = {}
    env = ROOT / '.env'
    if env.exists():
        for line in env.read_text().splitlines():
            m = re.match(r'\s*(CLOSING_BET_SLACK_[A-Z_]+)\s*=\s*(.*?)\s*$', line)
            if m:
                values[m.group(1)] = m.group(2).strip('\'"')
    get = lambda key: os.environ.get(key) or values.get(key, '')
    return get('CLOSING_BET_SLACK_USER_ID'), get('CLOSING_BET_SLACK_WORKSPACE')


def notification(state_path, action, link=None):
    path = Path(state_path)
    with path.with_suffix('.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = read(path)
        if action == 'claim':
            if state['notification'] != 'pending':
                return dict(send=False, state=state['notification'])
            user_id, workspace = slack_target()
            if not user_id:
                return dict(send=False, state='no_target', message='.env의 CLOSING_BET_SLACK_USER_ID 미설정')
            state['notification'] = 'sending'
            save(path, state)
            uri = 'obsidian://open?vault=Documents&file=' + quote('yuyupapa/주식투자_국장/' + state['filename'], safe='')
            return dict(send=True, user_id=user_id, workspace=workspace,
                        filename=state['filename'], path=state['path'], obsidian_uri=uri)
        if action == 'sent':
            if state['notification'] != 'sending' or not link:
                raise ValueError('발송 상태 또는 Slack 응답 링크 확인 필요')
            state.update(notification='sent', slack_link=link)
            save(path, state)
            return dict(send=False, state='sent')
        raise ValueError('알 수 없는 알림 동작')


def main():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest='command', required=True)
    for name in ('context', 'publish'):
        cmd = sub.add_parser(name)
        cmd.add_argument('packet', type=Path)
        if name == 'publish':
            cmd.add_argument('--analysis', type=Path)
            cmd.add_argument('--destination', type=Path, default=VAULT)
    cmd = sub.add_parser('notify')
    cmd.add_argument('state', type=Path)
    cmd.add_argument('action', choices=['claim', 'sent'])
    cmd.add_argument('--link')
    args = p.parse_args()
    if args.command == 'context':
        packet = read(args.packet)
        result = context(packet) if packet['mode'] == 'initial' else {k: v for k, v in packet.items() if k not in ('indices',)}
        out = args.packet.with_name(args.packet.stem + '-context.json')
        save(out, result)
        print(out)
    elif args.command == 'publish':
        result = publish(args.packet, args.analysis, args.destination)
        print(json.dumps({k: result[k] for k in ('path', 'filename', 'notification')}, ensure_ascii=False))
    else:
        print(json.dumps(notification(args.state, args.action, args.link), ensure_ascii=False))


if __name__ == '__main__':
    main()
