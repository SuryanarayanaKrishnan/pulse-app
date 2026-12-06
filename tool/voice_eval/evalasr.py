import sherpa_onnx as so, soundfile as sf, numpy as np, os, sys, time, json, glob
A='/tmp/asr'
def M(name):
    d=f'{A}/{name}'
    if name.startswith('sherpa-onnx-whisper'):
        t=name.split('-')[-1]
        return so.OfflineRecognizer.from_whisper(encoder=f'{d}/{t}-encoder.int8.onnx',decoder=f'{d}/{t}-decoder.int8.onnx',tokens=f'{d}/{t}-tokens.txt',num_threads=4,language='en',task='transcribe')
    if 'moonshine' in name and 'quantized' in name:
        return so.OfflineRecognizer.from_moonshine_v2(encoder=f'{d}/encoder_model.ort',decoder=f'{d}/decoder_model_merged.ort',tokens=f'{d}/tokens.txt',num_threads=4)
    if name.endswith('+hot'):
        b=name[:-4]; d=f'{A}/{b}'
        if 'parakeet' in b:
            return so.OfflineRecognizer.from_transducer(encoder=f'{d}/encoder.int8.onnx',decoder=f'{d}/decoder.int8.onnx',joiner=f'{d}/joiner.int8.onnx',tokens=f'{d}/tokens.txt',num_threads=4,model_type='nemo_transducer',decoding_method='modified_beam_search',hotwords_file='/tmp/asrwork/hot_lower.txt',hotwords_score=float(os.environ.get('HS','2.0')),modeling_unit='bpe',bpe_vocab='/tmp/asrwork/para.vocab')
        return so.OfflineRecognizer.from_transducer(encoder=f'{d}/encoder-epoch-30-avg-1.int8.onnx',decoder=f'{d}/decoder-epoch-30-avg-1.int8.onnx',joiner=f'{d}/joiner-epoch-30-avg-1.int8.onnx',tokens=f'{d}/tokens.txt',num_threads=4,decoding_method='modified_beam_search',hotwords_file='/tmp/asrwork/hot_upper.txt',hotwords_score=float(os.environ.get('HS','2.0')),modeling_unit='bpe',bpe_vocab='/tmp/asrwork/giga.vocab')
    if 'parakeet' in name:
        return so.OfflineRecognizer.from_transducer(encoder=f'{d}/encoder.int8.onnx',decoder=f'{d}/decoder.int8.onnx',joiner=f'{d}/joiner.int8.onnx',tokens=f'{d}/tokens.txt',num_threads=4,model_type='nemo_transducer')
    if 'gigaspeech' in name:
        return so.OfflineRecognizer.from_transducer(encoder=f'{d}/encoder-epoch-30-avg-1.int8.onnx',decoder=f'{d}/decoder-epoch-30-avg-1.int8.onnx',joiner=f'{d}/joiner-epoch-30-avg-1.int8.onnx',tokens=f'{d}/tokens.txt',num_threads=4)
    raise Exception(name)
name=sys.argv[1]; pat=sys.argv[2] if len(sys.argv)>2 else '*'
r=M(name); files=sorted(glob.glob(f'/tmp/asrwork/clips/{pat}.wav'))
out={}; audio=0; t0=time.time()
for f in files:
    x,sr=sf.read(f,dtype='float32'); audio+=len(x)/sr
    s=r.create_stream(); s.accept_waveform(sr,x); r.decode_stream(s)
    out[os.path.basename(f)[:-4]]=s.result.text.strip()
el=time.time()-t0
json.dump({'model':name,'rtf':el/audio,'hyp':out},open(f'/tmp/asrwork/hyp_{name}{os.environ.get("HS","")}.json','w'),indent=0)
print(name,'clips',len(files),'RTF %.3f'%(el/audio))
