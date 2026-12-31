extends RefCounted
## Fixed-capacity rolling real-time frame interval buffer. No allocation on push.
## FPS is 1000 / mean interval; 1% low is reciprocal of the mean of the slowest
## ceil(n*0.01) intervals (not the instantaneous minimum or p99 reciprocal).
const DEFAULT_CAPACITY:=600
const MIN_STAT_SAMPLES:=100
var _data:=PackedFloat64Array()
var _head:=0
var _used:=0
var _last_us:=-1

func _init(capacity:int=DEFAULT_CAPACITY)->void:
	_data.resize(maxi(1,capacity))

func size()->int:
	return _used

func capacity()->int:
	return _data.size()

func clear()->void:
	_head=0
	_used=0
	_last_us=-1

func push(ms:float)->bool:
	if not is_finite(ms) or ms <= 0.0:return false
	_data[_head]=ms
	_head=(_head+1)%_data.size()
	_used=mini(_used+1,_data.size())
	return true

func record_tick(now_us:int)->bool:
	var prior:=_last_us
	_last_us=now_us
	if prior<0 or now_us<=prior:return false
	return push(float(now_us-prior)*0.001)

func recent(limit:int=DEFAULT_CAPACITY)->PackedFloat64Array:
	var count:=mini(maxi(limit,0),_used)
	var values:=PackedFloat64Array()
	values.resize(count)
	var start:=posmod(_head-count,_data.size())
	for i in count:
		values[i]=_data[(start+i)%_data.size()]
	return values

func summary()->Dictionary:
	var out:Dictionary={"samples":_used,"capacity":_data.size(),"latest_ms":null,
		"mean_ms":null,"fps":null,"p95_ms":null,"p99_ms":null,"low_1_fps":null,"span_s":null}
	if _used==0:return out
	out.latest_ms=_data[posmod(_head-1,_data.size())]
	if _used<MIN_STAT_SAMPLES:return out
	var sorted:=recent(_used)
	sorted.sort()
	var total:=0.0
	for ms in sorted:total+=ms
	var mean:=total/float(_used)
	var slow_count:=maxi(1,ceili(float(_used)*.01))
	var slow_sum:=0.0
	for i in range(_used-slow_count,_used):slow_sum+=sorted[i]
	out.mean_ms=mean
	out.fps=1000.0/mean
	out.p95_ms=sorted[clampi(ceili(float(_used)*.95)-1,0,_used-1)]
	out.p99_ms=sorted[clampi(ceili(float(_used)*.99)-1,0,_used-1)]
	out.low_1_fps=1000.0/(slow_sum/float(slow_count))
	out.span_s=total*0.001
	return out
