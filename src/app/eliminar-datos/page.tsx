import type { Metadata } from 'next';

export const metadata: Metadata = {
  title: 'Eliminación de datos | Akar Automotores',
  description: 'Cómo pedirle a Akar Automotores que borre los datos de tus conversaciones por WhatsApp, Instagram y Messenger.',
};

const CONTACTO = 'marketing@akar.com.ar';

// Página pública (sin login): Meta pide una dirección con las instrucciones para borrar los datos.
export default function EliminacionDeDatos() {
  return (
    <main className="legal">
      <article className="legal-card">
        <div className="login-logo">A</div>
        <h1>Eliminación de datos</h1>
        <p className="legal-fecha">Akar Automotores · Última actualización: diciembre de 2026</p>

        <p>
          Si nos escribiste por WhatsApp, Instagram o Messenger y querés que borremos tus datos (tu nombre, tu número o
          usuario, y los mensajes y archivos de la conversación), podés pedirlo de cualquiera de estas dos formas:
        </p>
        <ol>
          <li>
            Escribinos a <a href={`mailto:${CONTACTO}`}>{CONTACTO}</a> con el asunto &quot;Eliminar mis datos&quot;,
            indicando el número de teléfono o el usuario desde el que nos escribiste.
          </li>
          <li>Decíselo directamente en la conversación: por ejemplo, &quot;quiero que borren mis datos&quot;.</li>
        </ol>

        <h2>Qué pasa después</h2>
        <p>
          Borramos tus datos de nuestros sistemas y te confirmamos por el mismo medio cuando esté hecho, dentro de los
          plazos de la Ley 25.326 de Protección de los Datos Personales. Si nos volvés a escribir más adelante, se
          inicia una conversación nueva.
        </p>

        <p>
          Más información en nuestra <a href="/privacidad">política de privacidad</a>.
        </p>
      </article>
    </main>
  );
}
