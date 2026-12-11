# cinza.py FOTO: a setinha ficou com o fundo cinza de "apertada"? FOTO é a faixa de 200x38 pt (em 2x)
# tirada com a setinha a 82 pt da borda esquerda, como faz o rodadas.sh. Responde CINZA ou limpo.
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('L')
pixels = im.crop((140, 8, 190, 64)).getdata()
cinza = sum(1 for v in pixels if 25 < v < 90)
print('CINZA' if cinza > 400 else 'limpo', cinza)
