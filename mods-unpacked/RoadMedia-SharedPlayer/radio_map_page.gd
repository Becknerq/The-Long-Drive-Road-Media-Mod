extends RefCounted

const HTML := """<!doctype html>
<html><head><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline' https://unpkg.com; style-src 'unsafe-inline' https://unpkg.com; connect-src https://tiles.openfreemap.org; img-src data: blob: https://tiles.openfreemap.org; worker-src blob:">
<link rel="stylesheet" href="https://unpkg.com/maplibre-gl@5.15.0/dist/maplibre-gl.css" integrity="sha384-mnM9NG1099tBMNxdDQNDKIxYcn/fmqQXFJvbT5l1MsrWvzfxBEffceBsw75/cW2R" crossorigin="anonymous">
<style>html,body,#map{height:100%;width:100%;margin:0}body{background:#d5e0e5}#message{position:absolute;top:8px;left:8px;z-index:2;background:white;padding:6px;max-width:80%;font:14px sans-serif}</style>
</head><body><div id="map"></div><div id="message">Loading map...</div>
<script src="https://unpkg.com/maplibre-gl@5.15.0/dist/maplibre-gl.js" integrity="sha384-YhF9vhIfvucb/wOyTQ2aaSCaHO3Tzp/lb74ZMq7t2VBHZfrW3+FojKSxIEVynxN8" crossorigin="anonymous"></script>
<script>
(() => {
	const message = document.getElementById('message');
	const send = (data) => window.ipc.postMessage(JSON.stringify(data));
	document.addEventListener('click', event => {
		const link = event.target.closest('a');
		if (!link) return;
		event.preventDefault();
		send({roadmedia_map:'link', url:link.href});
	}, true);
	if (!window.maplibregl) {
		message.textContent = 'Map library could not load. Check your connection.';
		send({roadmedia_map:'error', message:message.textContent});
		return;
	}
	let map;
	try {
		map = new maplibregl.Map({
			container:'map', style:'https://tiles.openfreemap.org/styles/liberty',
			center:[0,20], zoom:1.3, minZoom:1, maxZoom:16,
			attributionControl:true
		});
	} catch (error) {
		message.textContent = 'The map could not start: ' + String(error);
		send({roadmedia_map:'error', message:message.textContent});
		return;
	}
	map.addControl(new maplibregl.NavigationControl(), 'top-right');
	let ready = false;
	let pending = [];
	let reportedError = false;
	const update = () => {
		if (!ready) return;
		const features = pending.map(s => ({
			type:'Feature', geometry:{type:'Point', coordinates:[s.lon,s.lat]},
			properties:{id:s.id}
		}));
		map.getSource('stations').setData({type:'FeatureCollection', features});
	};
	window.roadMediaMap = {map, setStations(stations) { pending = stations; update(); }};
	map.on('error', () => {
		if (!reportedError) {
			reportedError = true;
			message.textContent = 'Some map data could not load. Check your connection.';
			send({roadmedia_map:'error', message:message.textContent});
		}
	});
	map.on('load', () => {
		map.addSource('stations', {type:'geojson', data:{type:'FeatureCollection',features:[]},
			cluster:true, clusterMaxZoom:14, clusterRadius:45});
		map.addLayer({id:'clusters', type:'circle', source:'stations',
			filter:['has','point_count'], paint:{'circle-color':'#236d9b',
			'circle-radius':['step',['get','point_count'],18,100,23,500,28],
			'circle-stroke-width':2, 'circle-stroke-color':'white'}});
		map.addLayer({id:'cluster-count', type:'symbol', source:'stations',
			filter:['has','point_count'], layout:{'text-field':['get','point_count_abbreviated'],
			'text-size':12}, paint:{'text-color':'white'}});
		map.addLayer({id:'station', type:'circle', source:'stations',
			filter:['!', ['has','point_count']], paint:{'circle-color':'#d2532f',
			'circle-radius':7, 'circle-stroke-width':2, 'circle-stroke-color':'white'}});
		map.on('click','clusters', async event => {
			const feature = event.features[0];
			const zoom = await map.getSource('stations').getClusterExpansionZoom(feature.properties.cluster_id);
			map.easeTo({center:feature.geometry.coordinates, zoom});
		});
		map.on('click','station', event => send({roadmedia_map:'select', id:event.features[0].properties.id}));
		for (const layer of ['clusters','station']) {
			map.on('mouseenter',layer,() => map.getCanvas().style.cursor='pointer');
			map.on('mouseleave',layer,() => map.getCanvas().style.cursor='');
		}
		ready = true;
		update();
		if (!reportedError) message.style.display = 'none';
		send({roadmedia_map:'ready'});
	});
})();
</script></body></html>"""
