import 'package:flutter/material.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../services/playlist_service.dart';
import '../services/monochrome_api.dart';
import '../services/audio_service.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';
import '../widgets/loopin_snackbar.dart';

class PlaylistsPage extends StatefulWidget { const PlaylistsPage({super.key}); @override State<PlaylistsPage> createState()=>_PlaylistsPageState(); }
class _PlaylistsPageState extends State<PlaylistsPage> {
 final _api=PlaylistService(); List<Playlist> _items=[]; bool _loading=true;
 @override void initState(){super.initState();_load();}
 Future<void> _load() async { try{final x=await _api.list();if(mounted)setState(()=>_items=x);}catch(e){if(mounted)LoopinSnackBar.show(context, e.toString());}finally{if(mounted)setState(()=>_loading=false);} }
 Future<void> _create() async {
   final ctl = TextEditingController();
   bool isPublic = false;
   final result = await showModalBottomSheet<Map<String, dynamic>>(
     context: context,
     isScrollControlled: true,
     backgroundColor: AppColors.surface,
     builder: (sheetContext) => StatefulBuilder(
       builder: (context, setSheet) => Padding(
         padding: EdgeInsets.only(
           left: 20,
           right: 20,
           top: 20,
           bottom: MediaQuery.of(context).viewInsets.bottom + 20,
         ),
         child: Column(
           mainAxisSize: MainAxisSize.min,
           crossAxisAlignment: CrossAxisAlignment.start,
           children: [
             const Text('Create playlist', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
             const SizedBox(height: 6),
             const Text('Build a collection and choose who can discover it.'),
             const SizedBox(height: 18),
             TextField(
               controller: ctl,
               autofocus: true,
               maxLength: 120,
               decoration: const InputDecoration(labelText: 'Playlist name', hintText: 'e.g. Late Night Malayalam'),
             ),
             const SizedBox(height: 8),
             const Text('Privacy', style: TextStyle(fontWeight: FontWeight.w700)),
             const SizedBox(height: 8),
             Row(
               children: [
                 Expanded(
                   child: ChoiceChip(
                     label: const Text('Private'),
                     avatar: const Icon(Icons.lock_outline, size: 18),
                     selected: !isPublic,
                     onSelected: (_) => setSheet(() => isPublic = false),
                   ),
                 ),
                 const SizedBox(width: 10),
                 Expanded(
                   child: ChoiceChip(
                     label: const Text('Public'),
                     avatar: const Icon(Icons.public, size: 18),
                     selected: isPublic,
                     onSelected: (_) => setSheet(() => isPublic = true),
                   ),
                 ),
               ],
             ),
             const SizedBox(height: 6),
             Text(
               isPublic ? 'Anyone using Loopin can discover and play this playlist.' : 'Only you can see and edit this playlist.',
               style: const TextStyle(color: AppColors.muted),
             ),
             const SizedBox(height: 18),
             SizedBox(
               width: double.infinity,
               child: FilledButton(
                 onPressed: () => Navigator.pop(sheetContext, {'name': ctl.text.trim(), 'is_public': isPublic}),
                 child: const Text('Create playlist'),
               ),
             ),
           ],
         ),
       ),
     ),
   );
   if (result == null || result['name'].toString().isEmpty) return;
   try {
     final playlist = await _api.create(result['name'].toString(), isPublic: result['is_public'] == true);
     if (mounted) {
       Navigator.push(context, MaterialPageRoute(builder: (_) => PlaylistDetailPage(playlist: playlist))).then((_) => _load());
     }
   } catch (e) {
     if (mounted) LoopinSnackBar.show(context, e.toString());
   }
 }

 @override Widget build(BuildContext context){
   final own=_items.where((p)=>p.owner==null || p.isPublic==false).toList();
   final publicItems=_items.where((p)=>p.isPublic && p.owner!=null).toList();
   return Scaffold(appBar:AppBar(title:const Text('Playlists'),actions:[IconButton(onPressed:_create,icon:const Icon(Icons.add_rounded))]),body:_loading?const Center(child:CircularProgressIndicator()):RefreshIndicator(onRefresh:_load,child:ListView(
     padding:const EdgeInsets.all(16),children:[
       Row(children:[const Expanded(child:Text('Your playlists',style:TextStyle(fontSize:20,fontWeight:FontWeight.w800))),IconButton(onPressed:_create,icon:const Icon(Icons.add_circle_outline))]),
       if(own.isEmpty) const Padding(padding:EdgeInsets.symmetric(vertical:28),child:Center(child:Text('Create your first playlist'))),
       ...own.map((p)=>_playlistTile(p,showOwner:false)),
       const SizedBox(height:28),
       const Text('Public playlists',style:TextStyle(fontSize:20,fontWeight:FontWeight.w800)),
       const SizedBox(height:10),
       if(publicItems.isEmpty) const Padding(padding:EdgeInsets.symmetric(vertical:28),child:Center(child:Text('No public playlists yet'))),
       ...publicItems.map((p)=>_playlistTile(p,showOwner:true)),
     ])));
 }
 Widget _playlistTile(Playlist p,{required bool showOwner})=>Card(child:ListTile(
   leading:CircleAvatar(backgroundImage:p.imageUrl!=null&&p.imageUrl!.isNotEmpty?NetworkImage(p.imageUrl!):null,child:p.imageUrl==null||p.imageUrl!.isEmpty?Icon(p.isPublic?Icons.public:Icons.lock_outline):null),
   title:Text(p.name),subtitle:Text(showOwner ? p.songCount.toString()+' songs · '+(p.owner??'Loopin') : p.songCount.toString()+' songs · '+(p.isPublic?'Public':'Private')),
   trailing:const Icon(Icons.chevron_right_rounded),
   onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>PlaylistDetailPage(playlist:p))).then((_){_load();}),
 ));
}
class PlaylistDetailPage extends StatefulWidget { final Playlist playlist; const PlaylistDetailPage({super.key,required this.playlist}); @override State<PlaylistDetailPage> createState()=>_PlaylistDetailPageState(); }
class _PlaylistDetailPageState extends State<PlaylistDetailPage> {
 final _api=PlaylistService(); List<PlaylistSong> _songs=[]; bool _loading=true; bool _canEdit=true;
 @override void initState(){super.initState();_load();}
 Future<void> _load() async {try{final d=await _api.detail(widget.playlist.id);final rows=(d['songs'] as List? ?? const []).whereType<Map>().map((x)=>PlaylistSong.fromJson(Map<String,dynamic>.from(x))).toList();if(mounted)setState((){_songs=rows;_canEdit=d['can_edit']!=false;});}catch(e){if(mounted)LoopinSnackBar.show(context, e.toString());}finally{if(mounted)setState(()=>_loading=false);}}
 Future<void> _add() async {if(!_canEdit)return;final changed=await showModalBottomSheet<bool>(context:context,isScrollControlled:true,backgroundColor:AppColors.surface,builder:(_)=>_AddSongsSheet(playlistId:widget.playlist.id,api:_api));if(changed==true)_load();}
 Future<void> _reorder(int oldIndex,int newIndex) async {if(!_canEdit)return;if(newIndex>oldIndex)newIndex--;final x=_songs.removeAt(oldIndex);_songs.insert(newIndex,x);setState((){});try{await _api.reorder(widget.playlist.id,_songs.map((x)=>x.songId).toList());}catch(_){_load();}}
 Future<void> _play() async {if(_songs.isEmpty)return;final audio=GlobalAudioService();await audio.playSong(_songs.first.toSong());if(mounted)Navigator.push(context,MaterialPageRoute(builder:(_)=>const MusicPlayerPage()));}
 @override Widget build(BuildContext context){return Scaffold(appBar:AppBar(title:Text(widget.playlist.name),actions:[if(_canEdit)IconButton(onPressed:_add,icon:const Icon(Icons.add_rounded))]),body:_loading?const Center(child:CircularProgressIndicator()):Column(children:[Padding(padding:const EdgeInsets.all(16),child:Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_songs.length.toString()+' songs',style:const TextStyle(fontWeight:FontWeight.w700)),if(widget.playlist.isPublic)const Text('Public playlist',style:TextStyle(fontSize:12,color:AppColors.muted))else const Text('Private playlist',style:TextStyle(fontSize:12,color:AppColors.muted))])),FilledButton.icon(onPressed:_play,icon:const Icon(Icons.play_arrow),label:const Text('Play'))])),Expanded(child:_songs.isEmpty?Center(child:_canEdit?OutlinedButton.icon(onPressed:_add,icon:const Icon(Icons.add),label:const Text('Add songs')):const Text('This playlist has no songs yet')):ReorderableListView.builder(itemCount:_songs.length,onReorder:_reorder,itemBuilder:(c,i){final s=_songs[i];return ListTile(key:ValueKey(s.id),leading:Icon(_canEdit?Icons.drag_handle:Icons.music_note),title:Text(s.title),subtitle:Text(s.artist),trailing:_canEdit?IconButton(icon:const Icon(Icons.remove_circle_outline),onPressed:()async{await _api.removeSong(widget.playlist.id,s.songId);_load();}):null);}))]) );}
}

class _AddSongsSheet extends StatefulWidget { final int playlistId; final PlaylistService api; const _AddSongsSheet({required this.playlistId,required this.api}); @override State<_AddSongsSheet> createState()=>_AddSongsSheetState(); }
class _AddSongsSheetState extends State<_AddSongsSheet> {
 final _search=TextEditingController(); final _searchApi=MonochromeApi(); Map<String,dynamic> _sources={}; List<Song> _results=[]; bool _loading=true; String _tab='Liked';
 @override void initState(){super.initState();_load();}
 Future<void> _load() async {try{final d=await widget.api.sources();if(mounted)setState(()=>_sources=d);}finally{if(mounted)setState(()=>_loading=false);}}
 Song _song(Map x)=>Song(id:x['song_id']?.toString()??'',title:x['title']?.toString()??'',artist:x['artist']?.toString()??'',album:x['album']?.toString(),imageUrl:x['image_url']?.toString()??'',mediaUrl:'');
 Future<void> _searchSongs() async {if(_search.text.trim().isEmpty)return;setState(()=>_loading=true);try{final x=await _searchApi.searchPage(_search.text.trim(),page:1,limit:30);if(mounted)setState(()=>_results=x);}finally{if(mounted)setState(()=>_loading=false);}}
 @override Widget build(BuildContext context){final raw=_sources[_tab.toLowerCase()] as List? ?? const [];final source=raw.whereType<Map>().map(_song).toList();final songs=_tab=='Search'?_results:source;return SafeArea(child:SizedBox(height:MediaQuery.of(context).size.height*.78,child:Column(children:[const SizedBox(height:12),const Text('Add songs',style:TextStyle(fontSize:22,fontWeight:FontWeight.w800)),Padding(padding:const EdgeInsets.all(16),child:TextField(controller:_search,onSubmitted:(_)=>_searchSongs(),decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'Search songs',suffixIcon:IconButton(onPressed:_searchSongs,icon:const Icon(Icons.arrow_forward))))),Row(mainAxisAlignment:MainAxisAlignment.center,children:['Liked','Recent','Search'].map((x)=>Padding(padding:const EdgeInsets.all(4),child:ChoiceChip(label:Text(x),selected:_tab==x,onSelected:(_){setState(()=>_tab=x);}))).toList()),Expanded(child:_loading?const Center(child:CircularProgressIndicator()):ListView.builder(itemCount:songs.length,itemBuilder:(c,i){final s=songs[i];return ListTile(title:Text(s.title),subtitle:Text(s.artist),trailing:IconButton(icon:const Icon(Icons.add_circle_outline),onPressed:()async{try{await widget.api.addSong(widget.playlistId,s);if(mounted)LoopinSnackBar.show(context, 'Added to playlist');}catch(e){if(mounted)LoopinSnackBar.show(context, e.toString());}}));}))])));}
}